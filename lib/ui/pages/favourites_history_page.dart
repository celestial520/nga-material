import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/layout.dart';
import '../../data/models/saved_topic.dart';
import '../../data/models/topic.dart';
import '../../data/models/topic_history.dart';
import '../../providers/app_providers.dart';
import '../widgets/topic_list_tile.dart';
import 'topic_detail_page.dart';

class FavouritesHistoryPage extends ConsumerStatefulWidget {
  const FavouritesHistoryPage({super.key});

  @override
  ConsumerState<FavouritesHistoryPage> createState() =>
      _FavouritesHistoryPageState();
}

class _FavouritesHistoryPageState extends ConsumerState<FavouritesHistoryPage> {
  SelectedTopic? _selected;
  SavedTopicRecord? _selectedOffline;

  void _openTopic(bool isTwoPane, int tid, int? fid, String? subject) {
    if (isTwoPane) {
      setState(() {
        _selected = (tid: tid, fid: fid, subject: subject, authorId: null);
      });
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TopicDetailPage(tid: tid, fid: fid, subject: subject),
        ),
      );
    }
  }

  void _openOffline(bool isTwoPane, SavedTopicRecord record) {
    if (isTwoPane) {
      setState(() {
        _selectedOffline = record;
        _selected = null;
      });
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TopicDetailPage(
            tid: record.tid,
            fid: record.fid,
            subject: record.subject,
            offlinePages: record.toDetailPages(),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MasterDetailLayout(
      masterBuilder: (_, isTwoPane) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('收藏与历史'),
            bottom: const TabBar(
              tabs: [
                Tab(text: '收藏帖子'),
                Tab(text: '浏览历史'),
                Tab(text: '离线'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              _FavouriteTopicsTab(
                selectedTid: _selected?.tid,
                isTwoPane: isTwoPane,
                onTap: (t) {
                  if (t.tid != null) {
                    _openTopic(isTwoPane, t.tid!, t.fid, t.subject);
                  }
                },
              ),
              _HistoryTab(
                onTap: (h) => _openTopic(isTwoPane, h.tid, h.fid, h.subject),
              ),
              _OfflineTab(
                selectedTid: _selectedOffline?.tid,
                onTap: (record) => _openOffline(isTwoPane, record),
              ),
            ],
          ),
        ),
      ),
      detailBuilder: (_) {
        final offline = _selectedOffline;
        if (offline != null) {
          return TopicDetailPage(
            key: ValueKey('offline-${offline.tid}'),
            tid: offline.tid,
            fid: offline.fid,
            subject: offline.subject,
            embedded: true,
            offlinePages: offline.toDetailPages(),
            onClose: () => setState(() => _selectedOffline = null),
          );
        }
        if (_selected == null) {
          return const MasterDetailEmptyPlaceholder(
            icon: Icons.bookmarks_outlined,
            title: '选择收藏或历史记录中的帖子',
          );
        }
        return TopicDetailPage(
          key: ValueKey('fav-${_selected!.tid}'),
          tid: _selected!.tid,
          fid: _selected!.fid,
          subject: _selected!.subject,
          embedded: true,
          onClose: () => setState(() => _selected = null),
        );
      },
    );
  }
}

class _FavouriteTopicsTab extends ConsumerStatefulWidget {
  const _FavouriteTopicsTab({
    this.selectedTid,
    required this.isTwoPane,
    required this.onTap,
  });

  final int? selectedTid;
  final bool isTwoPane;
  final ValueChanged<Topic> onTap;

  @override
  ConsumerState<_FavouriteTopicsTab> createState() =>
      _FavouriteTopicsTabState();
}

class _FavouriteTopicsTabState extends ConsumerState<_FavouriteTopicsTab> {
  Future<TopicListData>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = ref.read(topicRepositoryProvider).getFavouriteTopicList(1);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(accountProvider).value?.activeUser;
    if (user == null) {
      return const Center(child: Text('请先登录后查看云端收藏帖子'));
    }
    return FutureBuilder<TopicListData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('加载失败: ${snap.error}'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => setState(_reload),
                  child: const Text('重试'),
                ),
              ],
            ),
          );
        }
        final topics = snap.data?.topics ?? const [];
        if (topics.isEmpty) {
          return const Center(child: Text('暂无收藏帖子'));
        }
        return RefreshIndicator(
          onRefresh: () async => setState(_reload),
          child: ListView.builder(
            itemCount: topics.length,
            itemBuilder: (context, i) => TopicListTile(
              topic: topics[i],
              isSelected: widget.isTwoPane && widget.selectedTid == topics[i].tid,
              onTap: () => widget.onTap(topics[i]),
            ),
          ),
        );
      },
    );
  }
}

class _HistoryTab extends ConsumerStatefulWidget {
  const _HistoryTab({required this.onTap});

  final ValueChanged<TopicHistory> onTap;

  @override
  ConsumerState<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<_HistoryTab> {
  late Future<List<TopicHistory>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = ref.read(topicRepositoryProvider).getTopicHistories();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<TopicHistory>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snap.data ?? const [];
        if (list.isEmpty) {
          return const Center(child: Text('暂无浏览历史'));
        }
        return Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () async {
                  await ref.read(topicRepositoryProvider).deleteAllHistory();
                  ref.invalidate(historyTopicIdsProvider);
                  setState(_reload);
                },
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('清空历史'),
              ),
            ),
            Expanded(
              child: ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final item = list[i];
                  final listScale = ref.watch(
                    settingsProvider.select((s) => s.listFontScale),
                  );
                  return ListTile(
                    title: Text(
                      code_utils.unescapeHtml(item.subject),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15 * listScale),
                    ),
                    subtitle: Text(
                      [
                        if (item.author != null) item.author!,
                        if (item.time != null)
                          code_utils.formatPostDate(item.time!),
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 12 * listScale.clamp(0.9, 1.25),
                      ),
                    ),
                    onTap: () => widget.onTap(item),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _OfflineTab extends ConsumerStatefulWidget {
  const _OfflineTab({this.selectedTid, required this.onTap});

  final int? selectedTid;
  final ValueChanged<SavedTopicRecord> onTap;

  @override
  ConsumerState<_OfflineTab> createState() => _OfflineTabState();
}

class _OfflineTabState extends ConsumerState<_OfflineTab> {
  late Future<List<SavedTopicRecord>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = ref.read(savedTopicStoreProvider).list();
  }

  Future<void> _delete(SavedTopicRecord record) async {
    await ref.read(savedTopicStoreProvider).delete(record.tid);
    if (!mounted) return;
    setState(_reload);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return FutureBuilder<List<SavedTopicRecord>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snap.data ?? const <SavedTopicRecord>[];
        if (list.isEmpty) {
          return const Center(child: Text('暂无离线帖子\n长按帖子选择「保存整帖」即可离线阅读'));
        }
        return RefreshIndicator(
          onRefresh: () async => setState(_reload),
          child: ListView.builder(
            padding: const EdgeInsets.only(top: 4, bottom: 84),
            itemCount: list.length,
            itemBuilder: (context, i) {
              final record = list[i];
              final savedAt = DateTime.fromMillisecondsSinceEpoch(
                record.savedAtMs,
              );
              return Dismissible(
                key: ValueKey('offline-${record.tid}'),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 24),
                  color: scheme.errorContainer,
                  child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
                ),
                onDismissed: (_) => _delete(record),
                child: Card(
                  color: widget.selectedTid == record.tid
                      ? scheme.secondaryContainer.withValues(alpha: 0.55)
                      : scheme.surfaceContainerLow,
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    title: Text(
                      code_utils.unescapeHtml(record.subject),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      [
                        if (record.author != null && record.author!.isNotEmpty)
                          record.author!,
                        '已存 ${record.savedPages}/${record.totalPages} 页'
                            '${record.capped ? '（上限 50 页）' : ''}',
                        code_utils.formatDate(savedAt),
                      ].join(' · '),
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: IconButton(
                      tooltip: '删除离线帖子',
                      onPressed: () => _delete(record),
                      icon: const Icon(Icons.delete_outline, size: 20),
                    ),
                    onTap: () => widget.onTap(record),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
