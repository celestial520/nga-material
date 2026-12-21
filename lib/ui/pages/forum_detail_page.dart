import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout.dart';
import '../../core/page_transitions.dart';
import '../../core/scroll_behavior.dart';
import '../../core/scroll_visibility_controller.dart';
import '../../data/core/topic_parse_worker.dart';
import '../../data/models/block.dart';
import '../../data/models/forum.dart';
import '../../data/models/topic.dart';
import '../../providers/app_providers.dart';
import '../widgets/blocked_topic_tile.dart';
import '../widgets/error_retry_view.dart';
import '../widgets/topic_action_mixin.dart';
import '../widgets/topic_list_tile.dart';
import 'publish_page.dart';
import 'search_page.dart';
import 'topic_detail_page.dart';
import 'topic_route_helper.dart';

class ForumDetailPage extends ConsumerStatefulWidget {
  const ForumDetailPage({
    super.key,
    required this.fid,
    required this.title,
    this.type = 0,
  });

  final int fid;
  final String title;
  final int type;

  @override
  ConsumerState<ForumDetailPage> createState() => _ForumDetailPageState();
}

class _ForumDetailPageState extends ConsumerState<ForumDetailPage>
    with TopicActionMixin<ForumDetailPage> {
  final List<Topic> _topics = [];
  List<ChildForum> _subForums = [];
  int _page = 1;
  int _maxPage = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _recommendOnly = false;
  Object? _error;
  SelectedTopic? _selectedTopic;
  final ScrollController _scrollCtrl = ScrollController();
  final ScrollVisibilityController _scrollVis = ScrollVisibilityController();

  /// 被折叠屏蔽、但用户临时点开查看的帖子。
  final Set<int> _expandedBlocked = {};
  Animation<double>? _routeAnimation;

  @override
  void initState() {
    super.initState();
    TopicParseWorker.instance.warmUp();
    _load(refresh: true);
    _scrollCtrl.addListener(_onScroll);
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
    if (_loadingMore || _loading || _page >= _maxPage) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 280) {
      _load(refresh: false);
    }
  }

  @override
  void onTopicBlocked(BlockedTopicRule rule) {
    setState(() => _expandedBlocked.remove(rule.tid));
  }

  void _openSubForum(ChildForum sf, {Rect? sourceRect}) {
    Navigator.of(context).push(
      SourceContainerPageRoute<void>(
        sourceRect: sourceRect,
        sourceBorderRadius: 14.0,
        builder: (_) => ForumDetailPage(
          fid: sf.fid,
          title: sf.name,
          type: sf.type,
        ),
      ),
    );
  }

  Future<void> _openSubForumManager() async {
    if (_subForums.isEmpty) return;
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SubForumManagerSheet(
        parentFid: widget.fid,
        initialSubForums: _subForums,
        onToggleVisible: (sf, nextVisible) async {
          final subTid = sf.tid;
          if (subTid == null || subTid == 0) {
            throw const FormatException('该子版块不支持切换展示状态');
          }
          await ref.read(forumRepositoryProvider).setSubForumVisible(
                parentFid: widget.fid,
                subTid: subTid,
                visible: nextVisible,
              );
          if (!mounted) return;
          setState(() {
            _subForums = [
              for (final item in _subForums)
                if (item.identity == sf.identity)
                  item.copyWith(selected: nextVisible)
                else
                  item,
            ];
          });
        },
        onOpenSubForum: (sf) {
          Navigator.of(context).pop(false);
          _openSubForum(sf);
        },
      ),
    );
    if (changed == true && mounted) {
      await _load(refresh: true);
    }
  }

  void _openTopic(
    BuildContext context,
    Topic topic, {
    required bool isTwoPane,
    Rect? sourceRect,
  }) {
    if (topic.tid == null) return;
    if (isTwoPane) {
      setState(() {
        _selectedTopic = (
          tid: topic.tid!,
          fid: topic.fid ?? widget.fid,
          subject: topic.subject,
          authorId: null,
        );
      });
    } else {
      Navigator.of(context).push(
        buildTopicRoute<void>(
          mode: ref.read(settingsProvider).threadReadMode,
          tid: topic.tid!,
          fid: topic.fid ?? widget.fid,
          subject: topic.subject,
          sourceRect: sourceRect,
        ),
      );
    }
  }

  Future<void> _load({required bool refresh}) async {
    if (refresh) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
      });
    } else {
      setState(() => _loadingMore = true);
    }

    final targetPage = refresh ? 1 : _page + 1;
    try {
      final data = await ref.read(topicRepositoryProvider).getTopicList(
            fid: widget.fid,
            page: targetPage,
            recommend: _recommendOnly,
            type: widget.type,
          );
      if (!mounted) return;
      if (refresh) {
        await waitForRouteTransition(_routeAnimation);
        if (!mounted) return;
      }
      setState(() {
        if (refresh) {
          _topics
            ..clear()
            ..addAll(data.topics);
          if (data.forum.subForums.isNotEmpty) {
            _subForums = data.forum.subForums;
          }
        } else {
          _topics.addAll(data.topics);
        }
        _page = targetPage;
        _maxPage = data.maxPage;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final favForums = ref.watch(favouriteForumsProvider).value ?? const [];
    final isFav = favForums.any(
      (f) => f.fid == widget.fid && f.type == widget.type,
    );
    final visitedIds = ref.watch(historyTopicIdsProvider).value ?? const <int>{};
    final blockMatcher = ref.watch(blockMatcherProvider);
    final blockedRules = ref.watch(blockedTopicRulesProvider);
    final rows = <({Topic topic, BlockedTopicRule? rule})>[];
    for (final topic in _topics) {
      if (blockMatcher.matchesTopic(topic)) continue;
      final tid = topic.tid;
      final rule = tid == null ? null : blockedRules[tid];
      if (rule != null && rule.mode == BlockedTopicMode.hide) continue;
      rows.add((topic: topic, rule: rule));
    }

    return MasterDetailLayout(
      masterBuilder: (paneContext, isTwoPane) => Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            IconButton(
              tooltip: _recommendOnly ? '全部主题' : '只看精华',
              onPressed: () {
                setState(() => _recommendOnly = !_recommendOnly);
                _load(refresh: true);
              },
              icon: Icon(_recommendOnly ? Icons.star : Icons.star_outline),
            ),
            IconButton(
              tooltip: '版内搜索',
              onPressed: () {
                Navigator.of(context).push(
                  SpringOptionPageRoute<void>(
                    builder: (_) => SearchPage(initialFid: widget.fid),
                  ),
                );
              },
              icon: const Icon(Icons.search),
            ),
            IconButton(
              tooltip: isFav ? '取消收藏版块' : '收藏版块',
              onPressed: () {
                ref.read(favouriteForumsProvider.notifier).toggle(
                      Forum(widget.fid, widget.title, type: widget.type),
                    );
              },
              icon: Icon(isFav ? Icons.favorite : Icons.favorite_border),
            ),
          ],
        ),
        body: Column(
          children: [
            if (_subForums.isNotEmpty)
              SizedBox(
                height: 48,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  scrollDirection: Axis.horizontal,
                  itemCount: _subForums.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return ActionChip(
                        avatar: const Icon(Icons.tune_outlined, size: 16),
                        label: const Text('展示设置'),
                        onPressed: _openSubForumManager,
                      );
                    }
                    final sf = _subForums[index - 1];
                    final scheme = Theme.of(context).colorScheme;
                    return Builder(
                      builder: (itemCtx) => ActionChip(
                        avatar: sf.selected
                            ? Icon(
                                Icons.check_circle,
                                size: 15,
                                color: scheme.primary,
                              )
                            : null,
                        label: Text(sf.name),
                        onPressed: () {
                          final rect = captureWidgetRect(itemCtx);
                          _openSubForum(sf, sourceRect: rect);
                        },
                      ),
                    );
                  },
                ),
              ),
            Expanded(
              child: _loading && rows.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null && rows.isEmpty
                  ? ErrorRetryView(
                      error: _error!,
                      contextLabel: '版块 ${widget.title} (fid=${widget.fid})',
                      onRetry: () => _load(refresh: true),
                    )
                  : NotificationListener<ScrollNotification>(
                      onNotification: _scrollVis.handleNotification,
                      child: RefreshIndicator(
                        onRefresh: () => _load(refresh: true),
                        child: ListView.builder(
                          controller: _scrollCtrl,
                          physics: kAppBouncingScrollPhysics,
                          scrollCacheExtent: ScrollCacheExtent.pixels(800),
                        padding: const EdgeInsets.only(top: 4, bottom: 84),
                        itemCount: rows.length + (_loadingMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= rows.length) {
                            return const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            );
                          }
                          final row = rows[index];
                          final topic = row.topic;
                          final selected =
                              isTwoPane && _selectedTopic?.tid == topic.tid;
                          final rule = row.rule;
                          if (rule != null &&
                              !_expandedBlocked.contains(rule.tid)) {
                            return BlockedTopicTile(
                              rule: rule,
                              onExpand: () =>
                                  setState(() => _expandedBlocked.add(rule.tid)),
                              onRemove: () async {
                                await ref
                                    .read(settingsProvider.notifier)
                                    .removeBlockedTopic(rule.tid);
                                if (!mounted) return;
                                setState(() => _expandedBlocked.remove(rule.tid));
                              },
                            );
                          }
                          return TopicListTile(
                            onLongPress: () => showTopicActions(topic),
                            topic: topic,
                            isSelected: selected,
                            isVisited:
                                topic.tid != null &&
                                visitedIds.contains(topic.tid),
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
            ),
          ],
        ),
        floatingActionButton: ValueListenableBuilder<bool>(
          valueListenable: _scrollVis.controlsVisible,
          builder: (context, visible, child) => IgnorePointer(
            ignoring: !visible,
            child: AnimatedSlide(
              offset: visible ? Offset.zero : const Offset(0, 1.8),
              duration: const Duration(milliseconds: 240),
              curve: visible ? Curves.easeOutCubic : Curves.easeInCubic,
              child: AnimatedOpacity(
                opacity: visible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                child: child,
              ),
            ),
          ),
          child: FloatingActionButton(
            tooltip: '发布新主题',
            onPressed: () async {
              final sent = await Navigator.of(context).push<bool>(
                SpringOptionPageRoute<bool>(
                  builder: (_) => PublishPage(fid: widget.fid),
                ),
              );
              if (sent == true) _load(refresh: true);
            },
            child: const Icon(Icons.edit_outlined),
          ),
        ),
      ),
      detailBuilder: (_) => _selectedTopic == null
          ? const MasterDetailEmptyPlaceholder(
              icon: Icons.article_outlined,
              title: '选择一篇帖子开始阅读',
              subtitle: '平板横屏分栏模式：左侧浏览列表，右侧直接看帖与回复',
            )
          : TopicDetailPage(
              key: ValueKey('pane-${_selectedTopic!.tid}'),
              tid: _selectedTopic!.tid,
              fid: _selectedTopic!.fid,
              subject: _selectedTopic!.subject,
              embedded: true,
              onClose: () => setState(() => _selectedTopic = null),
            ),
    );
  }
}

class _SubForumManagerSheet extends StatefulWidget {
  const _SubForumManagerSheet({
    required this.parentFid,
    required this.initialSubForums,
    required this.onToggleVisible,
    required this.onOpenSubForum,
  });

  final int parentFid;
  final List<ChildForum> initialSubForums;
  final Future<void> Function(ChildForum subForum, bool visible) onToggleVisible;
  final void Function(ChildForum subForum) onOpenSubForum;

  @override
  State<_SubForumManagerSheet> createState() => _SubForumManagerSheetState();
}

class _SubForumManagerSheetState extends State<_SubForumManagerSheet> {
  late List<ChildForum> _items;
  final Set<String> _busyKeys = {};
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _items = List<ChildForum>.of(widget.initialSubForums);
  }

  Future<void> _toggle(ChildForum sf, bool nextVal) async {
    final key = sf.identity.storageKey;
    if (_busyKeys.contains(key)) return;
    setState(() => _busyKeys.add(key));
    try {
      await widget.onToggleVisible(sf, nextVal);
      if (!mounted) return;
      setState(() {
        _changed = true;
        _items = [
          for (final item in _items)
            if (item.identity == sf.identity)
              item.copyWith(selected: nextVal)
            else
              item,
        ];
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('设置失败：$e')),
      );
    } finally {
      if (mounted) {
        setState(() => _busyKeys.remove(key));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final selectedCount = _items.where((e) => e.selected).length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '子版块展示设置（已选 $selectedCount/${_items.length}）',
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '勾选要在当前版面显示的合集与子版块，点右侧箭头可直接进入',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(_changed),
                      child: const Text('完成'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final sf = _items[index];
                    final key = sf.identity.storageKey;
                    final busy = _busyKeys.contains(key);
                    final canToggle = sf.tid != null && sf.tid! > 0;
                    return ListTile(
                      leading: busy
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: Padding(
                                padding: EdgeInsets.all(2),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : Checkbox(
                              value: sf.selected,
                              onChanged: canToggle
                                  ? (v) {
                                      if (v != null) _toggle(sf, v);
                                    }
                                  : null,
                            ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              sf.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (sf.type == 1) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '合集',
                                style: textTheme.labelSmall?.copyWith(
                                  fontSize: 10,
                                  color: scheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: sf.desc != null && sf.desc!.isNotEmpty
                          ? Text(
                              sf.desc!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : (!canToggle ? const Text('仅支持点击进入') : null),
                      onTap: canToggle && !busy
                          ? () => _toggle(sf, !sf.selected)
                          : () => widget.onOpenSubForum(sf),
                      trailing: IconButton(
                        tooltip: '进入${sf.name}',
                        icon: const Icon(Icons.chevron_right),
                        onPressed: () => widget.onOpenSubForum(sf),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
