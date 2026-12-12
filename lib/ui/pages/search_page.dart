import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout.dart';
import '../../data/models/forum.dart';
import '../../data/models/topic.dart';
import '../../providers/app_providers.dart';
import '../widgets/topic_list_tile.dart';
import 'forum_detail_page.dart';
import 'topic_detail_page.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialFid});

  final int? initialFid;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _ctrl = TextEditingController();
  bool _searchContent = false;
  bool _searchForumMode = false;
  bool _loading = false;
  Object? _error;
  List<Topic> _topics = [];
  List<Forum> _forums = [];
  SelectedTopic? _selectedTopic;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final keyword = _ctrl.text.trim();
    if (keyword.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_searchForumMode) {
        final forums = await ref
            .read(forumRepositoryProvider)
            .searchForumByName(keyword);
        if (!mounted) return;
        setState(() {
          _forums = forums;
          _loading = false;
        });
      } else {
        final data = await ref.read(topicRepositoryProvider).searchTopic(
              keyword: keyword,
              fid: widget.initialFid,
              content: _searchContent,
            );
        if (!mounted) return;
        setState(() {
          _topics = data.topics;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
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
                        return ListTile(
                          leading: const Icon(Icons.forum_outlined),
                          title: Text(f.name),
                          subtitle: Text('FID: ${f.fid}'),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => ForumDetailPage(
                                  fid: f.fid,
                                  title: f.name,
                                  type: f.type,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    )
                  : _topics.isEmpty
                  ? const Center(child: Text('输入关键词开始搜索'))
                  : ListView.builder(
                      itemCount: _topics.length,
                      itemBuilder: (context, i) {
                        final t = _topics[i];
                        return TopicListTile(
                          topic: t,
                          isSelected: isTwoPane && _selectedTopic?.tid == t.tid,
                          onTap: () {
                            if (t.tid == null) return;
                            if (isTwoPane) {
                              setState(() {
                                _selectedTopic = (
                                  tid: t.tid!,
                                  fid: t.fid,
                                  subject: t.subject,
                                  authorId: null,
                                );
                              });
                            } else {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => TopicDetailPage(
                                    tid: t.tid!,
                                    fid: t.fid,
                                    subject: t.subject,
                                  ),
                                ),
                              );
                            }
                          },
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
