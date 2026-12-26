import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/layout.dart';
import '../../../core/page_transitions.dart';
import '../../../core/scroll_behavior.dart';
import '../../../core/scroll_visibility_controller.dart';
import '../../../core/ui_motion.dart';
import '../../../data/hupu/hupu_models.dart';
import '../../../data/models/block.dart';
import '../../../data/models/topic.dart';
import '../../../data/sources/forum_source.dart';
import '../../../providers/app_providers.dart';
import '../../widgets/block_topic_sheet.dart';
import '../../widgets/blocked_topic_tile.dart';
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
  final ScrollVisibilityController _scrollVis = ScrollVisibilityController();
  Animation<double>? _routeAnimation;

  List<HupuTopic> _topics = const [];
  final Set<String> _expandedBlockedTids = <String>{};
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  bool _sortByHot = false;
  int _loadGeneration = 0;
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeAnimation = ModalRoute.of(context)?.animation;
  }

  @override
  void dispose() {
    _scrollVis.dispose();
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
    final gen = reset ? ++_loadGeneration : _loadGeneration;
    if (reset) {
      setState(() {
        _loading = true;
        _loadingMore = false;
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
      if (reset) {
        await waitForRouteTransition(
          _routeAnimation,
          maxWait: const Duration(milliseconds: 220),
        );
      }
      if (!mounted || gen != _loadGeneration) return;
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
      if (!mounted || gen != _loadGeneration) return;
      if (reset && _topics.isNotEmpty) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('刷新失败：$e')),
        );
        return;
      }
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
    final normalizedSlug = normalizeHupuBoardSlug(widget.slug);
    final preset = kHupuDefaultBoards.where(
      (b) => normalizeHupuBoardSlug(b.slug) == normalizedSlug,
    );
    final board = preset.isNotEmpty
        ? preset.first
        : HupuBoard(
            slug: normalizedSlug,
            name: widget.title,
            category: '自定义',
            description: 'bbs.hupu.com/$normalizedSlug',
          );
    final added = await ref
        .read(hupuFavouriteBoardsProvider.notifier)
        .toggle(board);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 1),
        content: Text(
          added ? '已收藏「${board.name}」到我的收藏' : '已取消收藏「${board.name}」',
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
      isScrollControlled: true,
      sheetAnimationStyle: AppMotion.sheetAnimationStyle,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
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
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined),
              title: const Text('屏蔽此帖'),
              onTap: () async {
                Navigator.of(ctx).pop();
                final numTid = int.tryParse(topic.tid);
                if (numTid == null) return;
                final adapter = Topic(
                  tid: numTid,
                  subject: topic.title,
                  author: topic.author,
                  postDate: topic.postTimestamp,
                  lastPost: topic.postTimestamp,
                );
                final rule = await showBlockTopicSheet(
                  context,
                  adapter,
                  source: ForumSource.hupu,
                );
                if (rule == null || !mounted) return;
                await ref
                    .read(settingsProvider.notifier)
                    .addBlockedTopic(rule);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    duration: Duration(seconds: 2),
                    content: Text('已添加帖子屏蔽规则'),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.filter_alt_off_outlined),
              title: const Text('屏蔽标题关键词'),
              onTap: () {
                Navigator.of(ctx).pop();
                _showBlockKeywordDialog(topic.title);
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
      ),
    );
  }

  Future<void> _showBlockKeywordDialog(String initialTitle) async {
    final ctrl = TextEditingController(text: initialTitle.trim());
    final word = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加标题屏蔽词'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '输入要屏蔽的关键词（可删减保留核心词）',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('添加屏蔽'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (word == null || word.isEmpty || !mounted) return;
    await ref.read(settingsProvider.notifier).addBlockWord(word);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已添加屏蔽词「$word」')),
    );
  }

  Future<void> _openNewTopicPage() async {
    final cleanSlug = widget.slug.trim();
    final url = cleanSlug.isNotEmpty
        ? 'https://bbs.hupu.com/$cleanSlug'
        : 'https://bbs.hupu.com/';
    final uri = Uri.tryParse(url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text('已在浏览器打开「${widget.title}」，登录后可发布新主题'),
      ),
    );
  }

  void _openTopic(
    BuildContext context,
    HupuTopic topic, {
    required bool isTwoPane,
    Rect? sourceRect,
  }) {
    // 同步 NGA 提速机制：点击时即刻预取第 1 页，延后标记已读以免抢占转场首帧
    ref.read(hupuRepositoryProvider).prefetchTopicDetail(topic.tid);
    Future<void>.delayed(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      unawaited(
        ref.read(hupuVisitedTopicIdsProvider.notifier).markVisited(topic.tid),
      );
    });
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
    final normalizedSlug = normalizeHupuBoardSlug(widget.slug);
    final isFav = favBoards.any(
      (b) => normalizeHupuBoardSlug(b.slug) == normalizedSlug,
    );
    final visitedIds = ref.watch(hupuVisitedTopicIdsProvider);
    final blockMatcher = ref.watch(blockMatcherProvider);
    final blockedTopicMap = ref.watch(hupuBlockedTopicRulesProvider);

    final visibleTopics = _topics.where((t) {
      final numTid = int.tryParse(t.tid);
      final topicRule = numTid != null ? blockedTopicMap[numTid] : null;
      if (topicRule != null && topicRule.mode == BlockedTopicMode.hide) {
        return false;
      }
      if (!blockMatcher.isEmpty &&
          (blockMatcher.matchesUser(username: t.author) ||
              blockMatcher.matchesText(t.title))) {
        return false;
      }
      return true;
    }).toList(growable: false);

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
                  ? '${widget.title}（热门）'
                  : widget.title,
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
              tooltip: isFav ? '取消收藏版块' : '收藏到我的收藏',
              onPressed: _toggleBoardFavourite,
              icon: Icon(
                isFav ? Icons.favorite : Icons.favorite_border,
                color: isFav ? scheme.primary : null,
              ),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null && visibleTopics.isEmpty
            ? ErrorRetryView(
                error: _error!,
                contextLabel: '虎扑版块 ${widget.slug}',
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
                    : NotificationListener<ScrollNotification>(
                        onNotification: _scrollVis.handleNotification,
                        child: ListView.builder(
                          controller: _scrollCtrl,
                          physics: kAppBouncingScrollPhysics,
                          scrollCacheExtent: ScrollCacheExtent.pixels(800),
                          padding: const EdgeInsets.only(top: 6, bottom: 84),
                        itemCount: visibleTopics.length + 1,
                        itemBuilder: (context, index) {
                          if (index >= visibleTopics.length) {
                            return _buildFooter(scheme);
                          }
                          final topic = visibleTopics[index];
                          final numTid = int.tryParse(topic.tid);
                          final topicRule =
                              numTid != null ? blockedTopicMap[numTid] : null;
                          final isExpanded =
                              _expandedBlockedTids.contains(topic.tid);
                          if (topicRule != null &&
                              topicRule.mode == BlockedTopicMode.collapse &&
                              !isExpanded) {
                            return BlockedTopicTile(
                              rule: topicRule,
                              onExpand: () => setState(
                                () => _expandedBlockedTids.add(topic.tid),
                              ),
                              onRemove: () => ref
                                  .read(settingsProvider.notifier)
                                  .removeBlockedTopic(
                                    topicRule.tid,
                                    source: ForumSource.hupu,
                                  ),
                            );
                          }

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
        floatingActionButton: ValueListenableBuilder<bool>(
          valueListenable: _scrollVis.controlsVisible,
          builder: (context, visible, child) => AnimatedSlide(
            duration: AppMotion.panelRevealDuration,
            curve: Curves.fastOutSlowIn,
            offset: visible ? Offset.zero : const Offset(0, 1.8),
            child: AnimatedOpacity(
              duration: AppMotion.panelRevealDuration,
              opacity: visible ? 1.0 : 0.0,
              child: IgnorePointer(ignoring: !visible, child: child),
            ),
          ),
          child: PressScale(
            style: AppPress.action,
            child: FloatingActionButton(
              heroTag: 'hupu-board-publish-${widget.slug}',
              tooltip: '发布新主题',
              onPressed: _openNewTopicPage,
              child: const Icon(Icons.edit_outlined),
            ),
          ),
        ),
      ),
      detailBuilder: (_) => _selectedTopic == null
          ? const MasterDetailEmptyPlaceholder(
              icon: Icons.article_outlined,
              title: '选择一篇虎扑帖子阅读',
              subtitle: '点击左侧列表中的帖子查看详情',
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
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: OutlinedButton.icon(
            onPressed: () => _load(page: _page + 1, reset: false),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('加载更多失败，点击重试'),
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
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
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
    final userNotes = ref.watch(
      settingsProvider.select((s) => s.userNotes),
    );
    final authorTrimmed = topic.author.trim();
    final authorNote = authorTrimmed.isNotEmpty && authorTrimmed != '虎扑JRs'
        ? (userNotes['hupu:$authorTrimmed'] ?? '').trim()
        : '';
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
                                ? scheme.onSurface.withValues(alpha: 0.42)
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
                            if (authorNote.isNotEmpty) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  authorNote,
                                  style: textTheme.labelSmall?.copyWith(
                                    color: scheme.onSecondaryContainer,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      if (topic.lights > 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.thumb_up_outlined,
                              size: 13 * listScale.clamp(0.9, 1.25),
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              '${topic.lights}',
                              style: textTheme.bodySmall?.copyWith(
                                fontSize:
                                    baseMetaSize * listScale.clamp(0.9, 1.25),
                                color: scheme.onSurfaceVariant,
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
