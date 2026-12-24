import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/page_transitions.dart';
import '../../../core/ui_motion.dart';
import '../../../data/hupu/hupu_models.dart';
import '../../../providers/app_providers.dart';
import '../../widgets/error_retry_view.dart';
import 'hupu_board_page.dart';
import 'hupu_topic_detail_page.dart';

/// 虎扑首页内容视图（嵌在首页顶部站点切换为「虎扑」时展示）：
/// - Tab 1：热榜精选（直接加载步行街热榜 `all-gambia`）
/// - Tab 2：虎扑版块（按分类展示常用版块 + 支持输入任意版块标识直达）
class HupuHomeBody extends StatelessWidget {
  const HupuHomeBody({super.key});

  @override
  Widget build(BuildContext context) {
    return const TabBarView(
      children: [
        _HupuHotFeedTab(),
        _HupuBoardsTab(),
      ],
    );
  }
}

class _HupuHotFeedTab extends ConsumerStatefulWidget {
  const _HupuHotFeedTab();

  @override
  ConsumerState<_HupuHotFeedTab> createState() => _HupuHotFeedTabState();
}

class _HupuHotFeedTabState extends ConsumerState<_HupuHotFeedTab>
    with AutomaticKeepAliveClientMixin {
  List<HupuTopic> _topics = const [];
  bool _loading = true;
  Object? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ref
          .read(hupuRepositoryProvider)
          .fetchBoardTopics('all-gambia', page: 1, boardName: '步行街热榜');
      if (!mounted) return;
      setState(() {
        _topics = result.topics;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  void _openTopic(BuildContext context, HupuTopic topic, {Rect? sourceRect}) {
    Navigator.of(context).push(
      SourceContainerPageRoute<void>(
        sourceRect: sourceRect,
        sourceBorderRadius: 16.0,
        builder: (_) => HupuTopicDetailPage(
          tid: topic.tid,
          initialTitle: topic.title,
          boardName: topic.boardName ?? '步行街热榜',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading && _topics.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _topics.isEmpty) {
      return ErrorRetryView(error: _error!, onRetry: _refresh);
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: _topics.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 120),
                Center(child: Text('暂无热榜帖子，下拉刷新试试')),
              ],
            )
          : ListView.builder(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: const EdgeInsets.only(top: 6, bottom: 24),
              itemCount: _topics.length,
              itemBuilder: (context, index) {
                final topic = _topics[index];
                return HupuTopicCard(
                  topic: topic,
                  onTap: () => _openTopic(context, topic),
                  onTapWithRect: (rect) =>
                      _openTopic(context, topic, sourceRect: rect),
                );
              },
            ),
    );
  }
}

class _HupuBoardsTab extends StatelessWidget {
  const _HupuBoardsTab();

  static const List<String> _categoryOrder = [
    '热门精选',
    '数码与生活',
    '游戏电竞',
    '体育竞技',
  ];

  void _openBoard(BuildContext context, HupuBoard board, {Rect? sourceRect}) {
    Navigator.of(context).push(
      SourceContainerPageRoute<void>(
        sourceRect: sourceRect,
        sourceBorderRadius: 16.0,
        builder: (_) => HupuBoardPage(slug: board.slug, title: board.name),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grouped = <String, List<HupuBoard>>{};
    for (final b in kHupuDefaultBoards) {
      grouped.putIfAbsent(b.category, () => []).add(b);
    }

    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        for (final category in _categoryOrder)
          if (grouped[category] != null && grouped[category]!.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              sliver: SliverToBoxAdapter(
                child: Text(
                  category,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 200,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 2.35,
                ),
                itemCount: grouped[category]!.length,
                itemBuilder: (context, index) {
                  final board = grouped[category]![index];
                  return _HupuBoardCard(
                    board: board,
                    onTap: (rect) => _openBoard(context, board, sourceRect: rect),
                  );
                },
              ),
            ),
          ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }
}

class _HupuBoardCard extends StatelessWidget {
  const _HupuBoardCard({required this.board, required this.onTap});

  final HupuBoard board;
  final ValueChanged<Rect?> onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return PressScale(
      style: AppPress.card,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onTap(captureWidgetRect(context)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    board.name.substring(0, 1),
                    style: textTheme.titleSmall?.copyWith(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        board.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (board.description.isNotEmpty)
                        Text(
                          board.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 弹窗输入任意虎扑版块 slug（如 `bxj`、`digital`、`lol`）快速直达。
Future<void> showOpenCustomHupuBoardDialog(BuildContext context) async {
  final ctrl = TextEditingController();
  final slug = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('打开虎扑版块'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: '版块路径标识',
          hintText: '例如 bxj、digital、lol、nba',
          prefixText: 'bbs.hupu.com/',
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
          child: const Text('进入'),
        ),
      ],
    ),
  );
  ctrl.dispose();
  if (slug == null || slug.isEmpty || !context.mounted) return;
  await Navigator.of(context).push(
    SpringOptionPageRoute<void>(
      builder: (_) => HupuBoardPage(slug: slug, title: slug),
    ),
  );
}
