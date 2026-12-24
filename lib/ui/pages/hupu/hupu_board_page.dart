import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/layout.dart';
import '../../../core/page_transitions.dart';
import '../../../core/ui_motion.dart';
import '../../../data/hupu/hupu_models.dart';
import '../../../providers/app_providers.dart';
import '../../widgets/error_retry_view.dart';
import 'hupu_topic_detail_page.dart';

/// 虎扑版块帖子列表页（支持下拉刷新、触底加载更多与平板双栏）。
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
  int _page = 1;
  Object? _error;
  Object? _loadMoreError;
  HupuTopic? _selectedTopic;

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

  void _openTopic(
    BuildContext context,
    HupuTopic topic, {
    required bool isTwoPane,
    Rect? sourceRect,
  }) {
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
    return MasterDetailLayout(
      masterBuilder: (_, isTwoPane) => Scaffold(
        appBar: AppBar(
          title: Text('虎扑 · ${widget.title}'),
          actions: [
            IconButton(
              tooltip: '刷新',
              onPressed: () => _load(page: 1, reset: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _topics.isEmpty
            ? ErrorRetryView(
                error: _error!,
                onRetry: () => _load(page: 1, reset: true),
              )
            : RefreshIndicator(
                onRefresh: () => _load(page: 1, reset: true),
                child: _topics.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: const [
                          SizedBox(height: 120),
                          Center(child: Text('暂无帖子，下拉重试')),
                        ],
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        padding: const EdgeInsets.only(top: 6, bottom: 24),
                        itemCount: _topics.length + 1,
                        itemBuilder: (context, index) {
                          if (index >= _topics.length) {
                            return _buildFooter(scheme);
                          }
                          final topic = _topics[index];
                          return HupuTopicCard(
                            topic: topic,
                            isSelected:
                                isTwoPane && _selectedTopic?.tid == topic.tid,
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

/// 虎扑帖子列表卡片，风格与 NGA 的 [TopicListTile] 保持一致。
class HupuTopicCard extends ConsumerWidget {
  const HupuTopicCard({
    super.key,
    required this.topic,
    required this.onTap,
    this.onTapWithRect,
    this.isSelected = false,
  });

  final HupuTopic topic;
  final VoidCallback onTap;
  final ValueChanged<Rect?>? onTapWithRect;
  final bool isSelected;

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
                            fontWeight: FontWeight.w500,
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
