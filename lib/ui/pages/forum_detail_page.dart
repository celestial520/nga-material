import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout.dart';
import '../../data/models/block.dart';
import '../../data/models/forum.dart';
import '../../data/models/topic.dart';
import '../../providers/app_providers.dart';
import '../widgets/block_topic_sheet.dart';
import '../widgets/blocked_topic_tile.dart';
import '../widgets/error_retry_view.dart';
import '../widgets/save_topic_dialog.dart';
import '../widgets/topic_action_sheet.dart';
import '../widgets/topic_list_tile.dart';
import 'publish_page.dart';
import 'search_page.dart';
import 'topic_detail_page.dart';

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

class _ForumDetailPageState extends ConsumerState<ForumDetailPage> {
  final List<Topic> _topics = [];
  List<Forum> _subForums = [];
  int _page = 1;
  int _maxPage = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _recommendOnly = false;
  Object? _error;
  SelectedTopic? _selectedTopic;
  final ScrollController _scrollCtrl = ScrollController();

  /// 被折叠屏蔽、但用户临时点开查看的帖子。
  final Set<int> _expandedBlocked = {};

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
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

  Future<void> _showTopicActions(Topic topic) async {
    final action = await showTopicActionSheet(context, topic);
    if (!mounted || action == null) return;
    switch (action) {
      case TopicAction.favourite:
        await _favouriteTopic(topic);
      case TopicAction.saveOffline:
        await _saveTopicOffline(topic);
      case TopicAction.block:
        await _blockTopic(topic);
    }
  }

  Future<void> _favouriteTopic(Topic topic) async {
    final tid = topic.tid;
    if (tid == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final message =
          await ref.read(topicRepositoryProvider).addFavouriteTopic(tid);
      if (!mounted) return;
      final text = message?.trim() ?? '';
      final failed = text.contains('错误') || text.contains('失败');
      messenger.showSnackBar(
        SnackBar(content: Text(failed ? '收藏失败：$text' : '已加入收藏')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('收藏失败：$e')));
    }
  }

  Future<void> _saveTopicOffline(Topic topic) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showSaveTopicDialog(
      context: context,
      topic: topic,
      repository: ref.read(topicRepositoryProvider),
      store: ref.read(savedTopicStoreProvider),
    );
    if (!mounted || result == null) return;
    if (result.cancelled) {
      messenger.showSnackBar(const SnackBar(content: Text('已取消保存')));
      return;
    }
    if (result.error != null) {
      messenger.showSnackBar(
        SnackBar(content: Text('保存失败：${result.error}')),
      );
      return;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.capped
              ? '已保存前 ${result.savedPages} 页（单次上限 50 页）'
              : '整帖已保存到离线列表（共 ${result.savedPages} 页）',
        ),
      ),
    );
  }

  Future<void> _blockTopic(Topic topic) async {
    final rule = await showBlockTopicSheet(context, topic);
    if (!mounted || rule == null) return;
    await ref.read(settingsProvider.notifier).addBlockedTopic(rule);
    if (!mounted) return;
    setState(() => _expandedBlocked.remove(rule.tid));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已${rule.mode.label}该主题')),
    );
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
                  MaterialPageRoute(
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
                  itemCount: _subForums.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final sf = _subForums[index];
                    return ActionChip(
                      label: Text(sf.name),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ForumDetailPage(
                              fid: sf.fid,
                              title: sf.name,
                              type: sf.type,
                            ),
                          ),
                        );
                      },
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
                  : RefreshIndicator(
                      onRefresh: () => _load(refresh: true),
                      child: ListView.builder(
                        controller: _scrollCtrl,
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
                            onLongPress: () => _showTopicActions(topic),
                            topic: topic,
                            isSelected: selected,
                            isVisited:
                                topic.tid != null &&
                                visitedIds.contains(topic.tid),
                            onTap: () {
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
                                  MaterialPageRoute(
                                    builder: (_) => TopicDetailPage(
                                      tid: topic.tid!,
                                      fid: topic.fid ?? widget.fid,
                                      subject: topic.subject,
                                    ),
                                  ),
                                );
                              }
                            },
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          tooltip: '发布新主题',
          onPressed: () async {
            final sent = await Navigator.of(context).push<bool>(
              MaterialPageRoute(builder: (_) => PublishPage(fid: widget.fid)),
            );
            if (sent == true) _load(refresh: true);
          },
          child: const Icon(Icons.edit_outlined),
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
