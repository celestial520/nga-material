import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout.dart';
import '../../core/page_transitions.dart';
import '../../core/search_paging.dart';
import '../../data/models/block.dart';
import '../../data/models/forum.dart';
import '../../data/models/topic.dart';
import '../../providers/app_providers.dart';
import '../widgets/blocked_topic_tile.dart';
import '../widgets/topic_action_mixin.dart';
import '../widgets/topic_list_tile.dart';
import 'forum_detail_page.dart';
import 'topic_detail_page.dart';
import 'topic_route_helper.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialFid});

  final int? initialFid;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage>
    with TopicActionMixin<SearchPage> {
  final _ctrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  bool _searchContent = false;
  bool _searchForumMode = false;
  bool _loading = false;
  Object? _error;
  List<Topic> _topics = [];
  List<Forum> _forums = [];
  SelectedTopic? _selectedTopic;

  /// 已加载到第几页（帖子搜索）。
  int _page = 1;
  bool _loadingMore = false;
  bool _hasMore = false;
  Object? _loadMoreError;

  /// 当前结果对应的搜索条件，翻页时沿用，避免中途改输入框串页。
  String _activeKeyword = '';
  bool _activeSearchContent = false;

  /// 每次提交新搜索自增，用于丢弃旧请求的迟到回包。
  int _searchGeneration = 0;

  /// 被折叠屏蔽、但用户临时点开查看的帖子。
  final Set<int> _expandedBlocked = {};

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_searchForumMode || _loading || _loadingMore || !_hasMore) return;
    if (_loadMoreError != null) return;
    if (!_scrollCtrl.hasClients) return;
    if (_scrollCtrl.position.extentAfter < 350) {
      _loadMore();
    }
  }

  void _openSearchTopic(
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
          fid: topic.fid,
          subject: topic.subject,
          authorId: null,
        );
      });
    } else {
      Navigator.of(context).push(
        buildTopicRoute<void>(
          mode: ref.read(settingsProvider).threadReadMode,
          tid: topic.tid!,
          fid: topic.fid,
          subject: topic.subject,
          sourceRect: sourceRect,
        ),
      );
    }
  }

  Future<void> _submit() async {
    final keyword = _ctrl.text.trim();
    if (keyword.isEmpty) return;
    final generation = ++_searchGeneration;
    setState(() {
      _loading = true;
      _error = null;
      _loadMoreError = null;
      _loadingMore = false;
      if (!_searchForumMode) {
        _page = 1;
        _topics = [];
        _hasMore = true;
        _activeKeyword = keyword;
        _activeSearchContent = _searchContent;
      }
    });
    try {
      if (_searchForumMode) {
        final forums = await ref
            .read(forumRepositoryProvider)
            .searchForumByName(keyword);
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _forums = forums;
          _loading = false;
        });
      } else {
        final data = await ref.read(topicRepositoryProvider).searchTopic(
              keyword: keyword,
              fid: widget.initialFid,
              content: _activeSearchContent,
              page: 1,
            );
        if (!mounted || generation != _searchGeneration) return;
        setState(() {
          _topics = data.topics;
          _page = 1;
          _loading = false;
          _hasMore =
              data.topics.isNotEmpty &&
              (data.maxPage == 0 || 1 < data.maxPage);
        });
      }
    } catch (e) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _error = e;
        _loading = false;
        if (!_searchForumMode) _hasMore = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _loadMoreError != null) return;
    final keyword = _activeKeyword;
    if (keyword.isEmpty) return;
    final generation = _searchGeneration;
    final nextPage = _page + 1;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final data = await ref.read(topicRepositoryProvider).searchTopic(
            keyword: keyword,
            fid: widget.initialFid,
            content: _activeSearchContent,
            page: nextPage,
          );
      if (!mounted || generation != _searchGeneration) return;
      final merged = mergeSearchPage(
        current: _topics,
        incoming: data.topics,
        nextPage: nextPage,
        maxPage: data.maxPage,
      );
      setState(() {
        _topics = merged.topics;
        _page = nextPage;
        _hasMore = merged.hasMore;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _loadMoreError = e;
        _loadingMore = false;
      });
    }
  }

  /// 底部「点击重试」：先清掉错误标记，再重新请求同一页。
  void _retryLoadMore() {
    setState(() => _loadMoreError = null);
    _loadMore();
  }

  @override
  void onTopicBlocked(BlockedTopicRule rule) {
    setState(() => _expandedBlocked.remove(rule.tid));
  }

  Widget _buildListFooter(ColorScheme scheme) {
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
        onTap: _retryLoadMore,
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
            '没有更多结果了',
            style: TextStyle(color: scheme.outline, fontSize: 12),
          ),
        ),
      );
    }
    return const SizedBox(height: 8);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final blockMatcher = ref.watch(blockMatcherProvider);
    final blockedRules = ref.watch(blockedTopicRulesProvider);
    final visitedIds = ref.watch(historyTopicIdsProvider).value ?? const <int>{};
    final rows = <({Topic topic, BlockedTopicRule? rule})>[];
    for (final topic in _topics) {
      if (blockMatcher.matchesTopic(topic)) continue;
      final tid = topic.tid;
      final rule = tid == null ? null : blockedRules[tid];
      if (rule != null && rule.mode == BlockedTopicMode.hide) continue;
      rows.add((topic: topic, rule: rule));
    }

    return MasterDetailLayout(
      masterBuilder: (_, isTwoPane) => Scaffold(
        appBar: AppBar(
          title: Text(widget.initialFid != null ? '版内搜索' : '全站搜索'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: SearchBar(
                controller: _ctrl,
                hintText: _searchForumMode ? '输入版块名称...' : '输入帖子关键词...',
                leading: const Icon(Icons.search),
                trailing: [
                  IconButton(
                    tooltip: '搜索',
                    onPressed: _submit,
                    icon: const Icon(Icons.arrow_forward),
                  ),
                ],
                onSubmitted: (_) => _submit(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Wrap(
                spacing: 8,
                children: [
                  if (widget.initialFid == null)
                    ChoiceChip(
                      label: const Text('搜帖子'),
                      selected: !_searchForumMode,
                      onSelected: (_) =>
                          setState(() => _searchForumMode = false),
                    ),
                  if (widget.initialFid == null)
                    ChoiceChip(
                      label: const Text('搜版块'),
                      selected: _searchForumMode,
                      onSelected: (_) =>
                          setState(() => _searchForumMode = true),
                    ),
                  if (!_searchForumMode)
                    FilterChip(
                      label: const Text('包含正文'),
                      selected: _searchContent,
                      onSelected: (v) => setState(() => _searchContent = v),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('搜索失败：$_error'),
                      ),
                    )
                  : _searchForumMode
                  ? ListView.builder(
                      itemCount: _forums.length,
                      itemBuilder: (context, i) {
                        final f = _forums[i];
                        return Builder(
                          builder: (itemCtx) => ListTile(
                            leading: const Icon(Icons.forum_outlined),
                            title: Text(f.name),
                            subtitle: Text('FID: ${f.fid}'),
                            onTap: () {
                              final rect = captureWidgetRect(itemCtx);
                              Navigator.of(context).push(
                                SourceContainerPageRoute<void>(
                                  sourceRect: rect,
                                  sourceBorderRadius: 14.0,
                                  builder: (_) => ForumDetailPage(
                                    fid: f.fid,
                                    title: f.name,
                                    type: f.type,
                                  ),
                                ),
                              );
                            },
                          ),
                        );
                      },
                    )
                  : _topics.isEmpty
                  ? const Center(child: Text('输入关键词开始搜索'))
                  : ListView.builder(
                      controller: _scrollCtrl,
                      scrollCacheExtent: ScrollCacheExtent.pixels(800),
                      padding: const EdgeInsets.only(top: 4, bottom: 24),
                      itemCount: rows.length + 1,
                      itemBuilder: (context, index) {
                        if (index >= rows.length) {
                          return _buildListFooter(scheme);
                        }
                        final row = rows[index];
                        final topic = row.topic;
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
                          topic: topic,
                          onLongPress: () => showTopicActions(topic),
                          isSelected: isTwoPane && _selectedTopic?.tid == topic.tid,
                          isVisited:
                              topic.tid != null &&
                              visitedIds.contains(topic.tid),
                          onTap: () => _openSearchTopic(
                            context,
                            topic,
                            isTwoPane: isTwoPane,
                          ),
                          onTapWithRect: (rect) => _openSearchTopic(
                            context,
                            topic,
                            isTwoPane: isTwoPane,
                            sourceRect: rect,
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      detailBuilder: (_) => _selectedTopic == null
          ? const MasterDetailEmptyPlaceholder(
              icon: Icons.search,
              title: '选择搜索结果阅读',
            )
          : TopicDetailPage(
              key: ValueKey('search-${_selectedTopic!.tid}'),
              tid: _selectedTopic!.tid,
              fid: _selectedTopic!.fid,
              subject: _selectedTopic!.subject,
              embedded: true,
              onClose: () => setState(() => _selectedTopic = null),
            ),
    );
  }
}
