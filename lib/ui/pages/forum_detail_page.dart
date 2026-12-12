import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout.dart';
import '../../data/models/forum.dart';
import '../../data/models/topic.dart';
import '../../providers/app_providers.dart';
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
    final visibleTopics =
        _topics.where((t) => !blockMatcher.matchesTopic(t)).toList();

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
              child: _loading && visibleTopics.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null && visibleTopics.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('$_error', textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () => _load(refresh: true),
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: () => _load(refresh: true),
                      child: ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.only(top: 4, bottom: 84),
                        itemCount:
                            visibleTopics.length + (_loadingMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= visibleTopics.length) {
                            return const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            );
                          }
                          final topic = visibleTopics[index];
                          final selected =
                              isTwoPane && _selectedTopic?.tid == topic.tid;
                          return TopicListTile(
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
