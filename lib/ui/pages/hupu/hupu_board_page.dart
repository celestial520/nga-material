import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/layout.dart';
import '../../../core/page_transitions.dart';
import '../../../core/scroll_behavior.dart';
import '../../../core/ui_motion.dart';
import '../../../data/hupu/hupu_models.dart';
import '../../../data/sources/forum_source.dart';
import '../../../providers/app_providers.dart';
import '../../widgets/error_retry_view.dart';
import '../search_page.dart';
import 'hupu_topic_detail_page.dart';

/// 虎扑版块帖子列表页（对标 NGA ForumDetailPage：
/// 收藏切换、最新/热门切换、版内搜索、点击标题回顶、屏蔽过滤、长按快捷菜单、点击预取、已读置灰与平板双栏）。
class HupuBoardPage extends ConsumerStatefulWidget {
  const HupuBoardPage({
    super.key,
    required this.slug,
    required this.title,
  });

  final String slug;
  final String title;

  @override
  ConsumerState<HupuBoardPage> createState() => _HupuBoardPageState();
}

class _HupuBoardPageState extends ConsumerState<HupuBoardPage> {
  final ScrollController _scrollCtrl = ScrollController();

  List<HupuTopic> _topics = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _sortByHot = false;
  int _page = 1;
  Object? _error;
  Object? _loadMoreError;
  HupuTopic? _selectedTopic;

  bool get _canToggleSort {
    final normalized = normalizeHupuBoardSlug(widget.slug);
    return !normalized.endsWith('-hot') && !normalized.startsWith('all-');
  }

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _load(page: 1, reset: true);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || _loadingMore || !_hasMore || _loadMoreError != null) return;
    if (!_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.extentAfter < 360) {
      _load(page: _page + 1, reset: false);
    }
  }

  Future<void> _load({required int page, required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _loadMoreError = null;
      });
    } else {
      setState(() {
        _loadingMore = true;
        _loadMoreError = null;
      });
    }

    try {
      final result = await ref
          .read(hupuRepositoryProvider)
          .fetchBoardTopics(
            widget.slug,
            page: page,
            boardName: widget.title,
            sortByHot: _sortByHot,
          );
      if (!mounted) return;
      setState(() {
        if (reset) {
          _topics = result.topics;
        } else {
          final seen = {for (final t in _topics) t.tid};
          _topics = [
            ..._topics,
            for (final t in result.topics)
              if (seen.add(t.tid)) t,
          ];
        }
        _page = page;
        _hasMore = result.hasMore;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (reset) {
          _error = e;
          _loading = false;
        } else {
          _loadMoreError = e;
          _loadingMore = false;
        }
      });
    }
  }

  void _toggleSortMode() {
    setState(() => _sortByHot = !_sortByHot);
    _load(page: 1, reset: true);
  }

  Future<void> _toggleBoardFavourite() async {
    final preset = kHupuDefaultBoards.where((b) => b.slug == widget.slug);
    final board = preset.isNotEmpty
        ? preset.first
        : HupuBoard(
            slug: widget.slug,
            name: widget.title,
            category: '自定义',
            description: 'bbs.hupu.com/${widget.slug}',
          );
    final added = await ref
        .read(hupuFavouriteBoardsProvider.notifier)
        .toggle(board);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 1),
        content: Text(
          added ? '已收藏「${board.name}」到我的版块' : '已取消收藏「${board.name}」',
        ),
      ),
    );
  }

  Future<void> _showTopicActionSheet(HupuTopic topic) async {
    final isFavourited = ref
        .read(hupuFavouriteTopicsProvider)
        .any((t) => t.tid == topic.tid);
    final canBlockAuthor =
        topic.author.trim().isNotEmpty && topic.author.trim() != '虎扑JRs';
    final url = topic.webUrl;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                topic.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                isFavourited ? Icons.bookmark : Icons.bookmark_border,
              ),
              title: Text(isFavourited ? '取消收藏帖子' : '收藏帖子'),
              onTap: () async {
                Navigator.of(ctx).pop();
                final added = await ref
                    .read(hupuFavouriteTopicsProvider.notifier)
                    .toggle(
                      HupuSavedTopic(
                        tid: topic.tid,
                        title: topic.title,
                        author: topic.author,
                        boardName: topic.boardName ?? widget.title,
                        boardSlug: widget.slug,
                        savedAtMs: DateTime.now().millisecondsSinceEpoch,
                      ),
                    );
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    duration: const Duration(seconds: 1),
                    content: Text(added ? '已收藏到虎扑本地收藏' : '已取消收藏'),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('复制帖子链接'),
              onTap: () async {
                Navigator.of(ctx).pop();
                await Clipboard.setData(ClipboardData(text: url));
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    duration: Duration(seconds: 1),
                    content: Text('已复制帖子链接'),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_browser),
              title: const Text('在浏览器打开'),
              onTap: () async {
                Navigator.of(ctx).pop();
                final uri = Uri.tryParse(url);
                if (uri != null) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
            ),
            if (canBlockAuthor)
              ListTile(
                leading: Icon(
                  Icons.block,
                  color: Theme.of(ctx).colorScheme.error,
                ),
                title: Text(
                  '屏蔽作者「${topic.author}」',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await ref
                      .read(settingsProvider.notifier)
                      .addBlockUser(topic.author.trim());
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('已屏蔽「${topic.author}」')),
                  );
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _openTopic(
    BuildContext context,
    HupuTopic topic, {
    required bool isTwoPane,
    Rect? sourceRect,
  }) {
    // 同步 NGA 提速机制：点击时即刻预取第 1 页并记录已读
    ref.read(hupuRepositoryProvider).prefetchTopicDetail(topic.tid);
    unawaited(
      ref.read(hupuVisitedTopicIdsProvider.notifier).markVisited(topic.tid),
    );
    if (isTwoPane) {
      setState(() => _selectedTopic = topic);
      return;
    }
    Navigator.of(context).push(
      SourceContainerPageRoute<void>(
        sourceRect: sourceRect,
        sourceBorderRadius: 16.0,
        builder: (_) => HupuTopicDetailPage(
          tid: topic.tid,
          initialTitle: topic.title,
          boardName: topic.boardName ?? widget.title,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final favBoards = ref.watch(hupuFavouriteBoardsProvider);
    final isFav = favBoards.any((b) => b.slug == widget.slug);
    final visitedIds = ref.watch(hupuVisitedTopicIdsProvider);
    final blockMatcher = ref.watch(blockMatcherProvider);

    final visibleTopics = blockMatcher.isEmpty
        ? _topics
        : _topics
            .where(
              (t) =>
                  !blockMatcher.matchesUser(username: t.author) &&
                  !blockMatcher.matchesText(t.title),
            )
            .toList(growable: false);

    return MasterDetailLayout(
      masterBuilder: (_, isTwoPane) => Scaffold(
        appBar: AppBar(
          title: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_scrollCtrl.hasClients) {
                _scrollCtrl.animateTo(
                  0,
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                );
              }
            },
            child: Text(
              _sortByHot
                  ? '虎扑 · ${widget.title}（热门）'
                  : '虎扑 · ${widget.title}',
            ),
          ),
          actions: [
            if (_canToggleSort)
              IconButton(
                tooltip: _sortByHot ? '切换为最新回复' : '切换为热门帖子',
                onPressed: _toggleSortMode,
                icon: Icon(
                  _sortByHot
                      ? Icons.local_fire_department_rounded
                      : Icons.local_fire_department_outlined,
                  color: _sortByHot ? scheme.primary : null,
                ),
              ),
            IconButton(
              tooltip: '搜索虎扑',
              onPressed: () {
                Navigator.of(context).push(
                  SpringOptionPageRoute<void>(
                    builder: (_) =>
                        const SearchPage(initialSource: ForumSource.hupu),
                  ),
                );
              },
              icon: const Icon(Icons.search),
            ),
            IconButton(
              tooltip: isFav ? '取消收藏版块' : '收藏到我的版块',
              onPressed: _toggleBoardFavourite,
              icon: Icon(
                isFav ? Icons.star_rounded : Icons.star_border_rounded,
                color: isFav ? scheme.primary : null,
              ),
            ),
            IconButton(
              tooltip: '刷新',
              onPressed: () => _load(page: 1, reset: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null && visibleTopics.isEmpty
            ? ErrorRetryView(
                error: _error!,
                onRetry: () => _load(page: 1, reset: true),
              )
            : RefreshIndicator(
                onRefresh: () => _load(page: 1, reset: true),
                child: visibleTopics.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 120),
                          Center(child: Text('暂无帖子，下拉重试')),
                        ],
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        physics: kAppBouncingScrollPhysics,
                        scrollCacheExtent: ScrollCacheExtent.pixels(800),
                        padding: const EdgeInsets.only(top: 6, bottom: 24),
                        itemCount: visibleTopics.length + 1,
                        itemBuilder: (context, index) {
                          if (index >= visibleTopics.length) {
                            return _buildFooter(scheme);
                          }
                          final topic = visibleTopics[index];
                          return HupuTopicCard(
                            topic: topic,
                            isSelected:
                                isTwoPane && _selectedTopic?.tid == topic.tid,
                            isVisited: visitedIds.contains(topic.tid),
                            onTap: () => _openTopic(
                              context,
                              topic,
                              isTwoPane: isTwoPane,
                            ),
                            onTapWithRect: (rect) => _openTopic(
                              context,
                              topic,
                              isTwoPane: isTwoPane,
                              sourceRect: rect,
                            ),
                            onLongPress: () => _showTopicActionSheet(topic),
                          );
                        },
                      ),
              ),
      ),
      detailBuilder: (_) => _selectedTopic == null
          ? const MasterDetailEmptyPlaceholder(
              icon: Icons.article_outlined,
              title: '选择一篇虎扑帖子阅读',
            )
          : HupuTopicDetailPage(
              key: ValueKey('hupu-${_selectedTopic!.tid}'),
              tid: _selectedTopic!.tid,
              initialTitle: _selectedTopic!.title,
              boardName: _selectedTopic!.boardName ?? widget.title,
              embedded: true,
              onClose: () => setState(() => _selectedTopic = null),
            ),
    );
  }

  Widget _buildFooter(ColorScheme scheme) {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    if (_loadMoreError != null) {
      return InkWell(
        onTap: () => _load(page: _page + 1, reset: false),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Center(
            child: Text(
              '加载更多失败，点击重试',
              style: TextStyle(color: scheme.error, fontSize: 12.5),
            ),
          ),
        ),
      );
    }
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            '没有更多帖子了',
            style: TextStyle(color: scheme.outline, fontSize: 12),
          ),
        ),
      );
    }
    return const SizedBox(height: 8);
  }
}

/// 虎扑帖子列表卡片，风格与 NGA 的 [TopicListTile] 保持一致（含已读置灰与长按快捷操作）。
class HupuTopicCard extends ConsumerWidget {
  const HupuTopicCard({
    super.key,
    required this.topic,
    required this.onTap,
    this.onTapWithRect,
    this.onLongPress,
    this.isSelected = false,
    this.isVisited = false,
  });

  final HupuTopic topic;
  final VoidCallback onTap;
  final ValueChanged<Rect?>? onTapWithRect;
  final VoidCallback? onLongPress;
  final bool isSelected;
  final bool isVisited;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final listScale = ref.watch(
      settingsProvider.select((s) => s.listFontScale),
    );
    final baseTitleSize = textTheme.titleSmall?.fontSize ?? 14.0;
    final baseMetaSize = textTheme.bodySmall?.fontSize ?? 12.0;

    return RepaintBoundary(
      child: PressScale(
        style: AppPress.row,
        child: Card(
          color: isSelected
              ? scheme.secondaryContainer.withValues(alpha: 0.55)
              : scheme.surfaceContainerLow,
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onLongPress: onLongPress,
            onTap: () {
              if (onTapWithRect != null) {
                onTapWithRect!(captureWidgetRect(context));
              } else {
                onTap();
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          topic.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            fontSize: baseTitleSize * listScale,
                            fontWeight: isVisited
                                ? FontWeight.w400
                                : FontWeight.w500,
                            color: isVisited
                                ? scheme.onSurface.withValues(alpha: 0.52)
                                : scheme.onSurface,
                            height: 1.35,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? scheme.primary
                              : scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${topic.replies}',
                          style: textTheme.labelSmall?.copyWith(
                            fontSize: 11 * listScale.clamp(0.9, 1.25),
                            color: isSelected
                                ? scheme.onPrimary
                                : scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (topic.author.isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.person_outline,
                              size: 14 * listScale.clamp(0.9, 1.25),
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              topic.author,
                              style: textTheme.bodySmall?.copyWith(
                                fontSize:
                                    baseMetaSize * listScale.clamp(0.9, 1.25),
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      if (topic.lights > 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.lightbulb_outline,
                              size: 13 * listScale.clamp(0.9, 1.25),
                              color: scheme.tertiary,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '${topic.lights}',
                              style: textTheme.bodySmall?.copyWith(
                                fontSize:
                                    baseMetaSize * listScale.clamp(0.9, 1.25),
                                color: scheme.tertiary,
                              ),
                            ),
                          ],
                        ),
                      if (topic.timeText != null && topic.timeText!.isNotEmpty)
                        Text(
                          topic.timeText!,
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: baseMetaSize * listScale.clamp(0.9, 1.25),
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (topic.boardName != null &&
                          topic.boardName!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            topic.boardName!,
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      if (topic.hasImage)
                        Icon(
                          Icons.image_outlined,
                          size: 14,
                          color: scheme.primary,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
