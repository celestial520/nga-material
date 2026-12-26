import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/code_utils.dart' as code_utils;
import '../../core/layout.dart';
import '../../core/name_utils.dart';
import '../../core/page_transitions.dart';
import '../../core/ui_motion.dart';
import '../../core/scroll_behavior.dart';
import '../../data/models/favorite_folder.dart';
import '../../data/models/saved_topic.dart';
import '../../data/models/topic.dart';
import '../../data/hupu/hupu_models.dart';
import '../../data/models/topic_history.dart';
import '../../data/sources/forum_source.dart';
import '../../providers/app_providers.dart';
import '../widgets/error_retry_view.dart';
import '../widgets/favorite_folder_sheet.dart';
import '../widgets/topic_action_mixin.dart';
import '../widgets/topic_action_sheet.dart';
import '../widgets/topic_list_tile.dart';
import 'hupu/hupu_topic_detail_page.dart';
import 'topic_detail_page.dart';
import 'topic_route_helper.dart';

class FavouritesHistoryPage extends ConsumerStatefulWidget {
  const FavouritesHistoryPage({super.key});

  @override
  ConsumerState<FavouritesHistoryPage> createState() =>
      _FavouritesHistoryPageState();
}

class _FavouritesHistoryPageState extends ConsumerState<FavouritesHistoryPage> {
  ForumSource _source = ForumSource.nga;
  SelectedTopic? _selected;
  SavedTopicRecord? _selectedOffline;
  HupuSavedTopic? _selectedHupu;
  HupuOfflineTopic? _selectedHupuOffline;

  void _openHupuTopic(bool isTwoPane, HupuSavedTopic topic) {
    if (topic.lastPage <= 1) {
      ref.read(hupuRepositoryProvider).prefetchTopicDetail(topic.tid);
    }
    if (isTwoPane) {
      setState(() {
        _selectedHupu = topic;
        _selectedHupuOffline = null;
        _selected = null;
        _selectedOffline = null;
      });
    } else {
      Navigator.of(context).push(
        SpringOptionPageRoute<void>(
          builder: (_) => HupuTopicDetailPage(
            tid: topic.tid,
            initialTitle: topic.title,
            boardName: topic.boardName,
            initialPage: topic.lastPage > 1 ? topic.lastPage : null,
          ),
        ),
      );
    }
  }

  void _openHupuOffline(bool isTwoPane, HupuOfflineTopic record) {
    if (isTwoPane) {
      setState(() {
        _selectedHupuOffline = record;
        _selectedHupu = null;
        _selected = null;
        _selectedOffline = null;
      });
    } else {
      Navigator.of(context).push(
        SpringOptionPageRoute<void>(
          builder: (_) => HupuTopicDetailPage(
            tid: record.tid,
            initialTitle: record.title,
            boardName: record.boardName,
            offlineRecord: record,
          ),
        ),
      );
    }
  }

  void _openTopic(
    bool isTwoPane,
    int tid,
    int? fid,
    String? subject, {
    Rect? sourceRect,
  }) {
    if (isTwoPane) {
      setState(() {
        _selected = (tid: tid, fid: fid, subject: subject, authorId: null);
        _selectedOffline = null;
      });
    } else {
      Navigator.of(context).push(
        buildTopicRoute<void>(
          mode: ref.read(settingsProvider).threadReadMode,
          tid: tid,
          fid: fid,
          subject: subject,
          sourceRect: sourceRect,
        ),
      );
    }
  }

  void _openOffline(
    bool isTwoPane,
    SavedTopicRecord record, {
    Rect? sourceRect,
  }) {
    if (isTwoPane) {
      setState(() {
        _selectedOffline = record;
        _selected = null;
      });
    } else {
      Navigator.of(context).push(
        buildTopicRoute<void>(
          mode: ref.read(settingsProvider).threadReadMode,
          tid: record.tid,
          fid: record.fid,
          subject: record.subject,
          offlinePages: record.toDetailPages(),
          sourceRect: sourceRect,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHupu = _source == ForumSource.hupu;
    return MasterDetailLayout(
      masterBuilder: (_, isTwoPane) => DefaultTabController(
        key: ValueKey('fav-tabs-${_source.name}'),
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('收藏与历史'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: SegmentedButton<ForumSource>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: ForumSource.nga,
                      label: Text('NGA'),
                    ),
                    ButtonSegment(
                      value: ForumSource.hupu,
                      label: Text('虎扑'),
                    ),
                  ],
                  selected: {_source},
                  onSelectionChanged: (set) {
                    if (set.isNotEmpty) {
                      setState(() => _source = set.first);
                    }
                  },
                ),
              ),
            ],
            bottom: const TabBar(
              tabs: [
                Tab(text: '收藏帖子'),
                Tab(text: '浏览历史'),
                Tab(text: '离线'),
              ],
            ),
          ),
          body: TabBarView(
            physics: const BouncingScrollPhysics(),
            children: isHupu
                ? [
                    _HupuSavedListTab(
                      isHistory: false,
                      selectedTid: _selectedHupu?.tid,
                      onTap: (t) => _openHupuTopic(isTwoPane, t),
                    ),
                    _HupuSavedListTab(
                      isHistory: true,
                      selectedTid: _selectedHupu?.tid,
                      onTap: (t) => _openHupuTopic(isTwoPane, t),
                    ),
                    _HupuOfflineListTab(
                      selectedTid: _selectedHupuOffline?.tid,
                      onTap: (record) => _openHupuOffline(isTwoPane, record),
                    ),
                  ]
                : [
                    _FavouriteTopicsTab(
                      selectedTid: _selected?.tid,
                      isTwoPane: isTwoPane,
                      onTap: (t, sourceRect) {
                        if (t.tid != null) {
                          _openTopic(
                            isTwoPane,
                            t.tid!,
                            t.fid,
                            t.subject,
                            sourceRect: sourceRect,
                          );
                        }
                      },
                    ),
                    _HistoryTab(
                      selectedTid: _selected?.tid,
                      isTwoPane: isTwoPane,
                      onTap: (h, sourceRect) => _openTopic(
                        isTwoPane,
                        h.tid,
                        h.fid,
                        h.subject,
                        sourceRect: sourceRect,
                      ),
                    ),
                    _OfflineTab(
                      selectedTid: _selectedOffline?.tid,
                      onTap: (record, sourceRect) =>
                          _openOffline(isTwoPane, record, sourceRect: sourceRect),
                    ),
                  ],
          ),
        ),
      ),
      detailBuilder: (_) {
        if (isHupu) {
          final hupuOffline = _selectedHupuOffline;
          if (hupuOffline != null) {
            return HupuTopicDetailPage(
              key: ValueKey('hupu-offline-${hupuOffline.tid}'),
              tid: hupuOffline.tid,
              initialTitle: hupuOffline.title,
              boardName: hupuOffline.boardName,
              embedded: true,
              offlineRecord: hupuOffline,
              onClose: () => setState(() => _selectedHupuOffline = null),
            );
          }
          final hupu = _selectedHupu;
          if (hupu == null) {
            return const MasterDetailEmptyPlaceholder(
              icon: Icons.bookmarks_outlined,
              title: '选择虎扑收藏、历史或离线记录中的帖子',
            );
          }
          return HupuTopicDetailPage(
            key: ValueKey('hupu-fav-${hupu.tid}-${hupu.lastPage}'),
            tid: hupu.tid,
            initialTitle: hupu.title,
            boardName: hupu.boardName,
            initialPage: hupu.lastPage > 1 ? hupu.lastPage : null,
            embedded: true,
            onClose: () => setState(() => _selectedHupu = null),
          );
        }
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
  final void Function(Topic topic, Rect? sourceRect) onTap;

  @override
  ConsumerState<_FavouriteTopicsTab> createState() =>
      _FavouriteTopicsTabState();
}

class _FavouriteTopicsTabState extends ConsumerState<_FavouriteTopicsTab>
    with TopicActionMixin<_FavouriteTopicsTab> {
  Future<TopicListData>? _future;

  /// null = 全部收藏；'' = 默认收藏夹；其它为自定义 folder id。
  String? _folderId;
  List<FavoriteFolder> _folders = const [];
  int _page = 1;
  int _loadGen = 0;
  String? _lastUid;
  final Map<int, int> _topicPageMap = {};
  List<Topic> _topics = const [];
  bool _loadingMore = false;
  bool _hasMore = false;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _lastUid = ref.read(accountProvider).value?.activeUser?.uid;
    _loadFolders();
    _reload();
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients ||
        _loadingMore ||
        !_hasMore ||
        _future == null) {
      return;
    }
    if (_scrollCtrl.position.extentAfter < 300) _loadMore();
  }

  Future<void> _loadFolders() async {
    String uid = '';
    try {
      final account = await ref.read(accountProvider.future);
      uid = account.activeUser?.uid ?? '';
    } catch (_) {
      uid = ref.read(accountProvider).value?.activeUser?.uid ?? '';
    }
    if (!mounted || uid.isEmpty) return;
    try {
      final folders = await ref
          .read(topicRepositoryProvider)
          .getFavoriteFolders(uid);
      if (mounted) setState(() => _folders = folders);
    } catch (_) {}
  }

  void _reload() {
    _loadGen++;
    _page = 1;
    _topics = const [];
    _topicPageMap.clear();
    _loadingMore = false;
    _hasMore = false;
    _future = ref
        .read(topicRepositoryProvider)
        .getFavouriteTopicList(1, folderId: _folderId);
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final gen = _loadGen;
    final nextPage = _page + 1;
    setState(() => _loadingMore = true);
    try {
      final data = await ref
          .read(topicRepositoryProvider)
          .getFavouriteTopicList(nextPage, folderId: _folderId);
      if (!mounted || gen != _loadGen) return;
      final existing = _topics.map((t) => t.tid).toSet();
      final merged = <Topic>[..._topics];
      for (final t in data.topics) {
        if (t.tid != null && existing.contains(t.tid)) continue;
        if (t.tid != null) _topicPageMap[t.tid!] = nextPage;
        merged.add(t);
      }
      setState(() {
        _topics = List.unmodifiable(merged);
        _page = nextPage;
        _hasMore =
            data.topics.isNotEmpty &&
            (data.maxPage == 0 || nextPage < data.maxPage);
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted && gen == _loadGen) setState(() => _loadingMore = false);
    }
  }

  Future<void> _removeFavourite(Topic topic) async {
    final tid = topic.tid;
    if (tid == null) return;
    final folderId = _folderId;
    final itemPage = _topicPageMap[tid] ?? 1;
    try {
      if (folderId == null || folderId.isEmpty) {
        await ref
            .read(topicRepositoryProvider)
            .deleteFavouriteTopic(tid, itemPage);
      } else {
        await ref
            .read(topicRepositoryProvider)
            .removeTopicFromFolder(tid, folderId);
      }
      if (!mounted) return;
      setState(_reload);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已移出收藏夹')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('移除失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(accountProvider).value?.activeUser;
    final currentUid = user?.uid;
    if (currentUid != _lastUid) {
      _lastUid = currentUid;
      if (currentUid != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _loadFolders();
          setState(_reload);
        });
      }
    }
    if (user == null) {
      return const Center(child: Text('请先登录后查看云端收藏帖子'));
    }
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<TopicListData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && _page == 1) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError && _page == 1) {
          return Center(
            child: ErrorRetryView(
              error: snap.error ?? '未知错误',
              contextLabel: '收藏夹 ${_folderId ?? '全部'}',
              onRetry: () => setState(_reload),
            ),
          );
        }
        if (snap.hasData && _page == 1) {
          _topics = snap.data!.topics;
          for (final t in _topics) {
            if (t.tid != null) _topicPageMap[t.tid!] = 1;
          }
          _hasMore = snap.data!.topics.isNotEmpty &&
              (snap.data!.maxPage == 0 || 1 < snap.data!.maxPage);
        }
        final topics = _topics;
        return Column(
          children: [
            _buildFolderBar(scheme),
            Expanded(
              child: topics.isEmpty
                  ? const Center(child: Text('该收藏夹暂无帖子'))
                  : RefreshIndicator(
                      onRefresh: () async => setState(_reload),
                      child: ListView.builder(
                        controller: _scrollCtrl,
                        physics: kAppBouncingScrollPhysics,
                        padding: const EdgeInsets.only(bottom: 84),
                        itemCount: topics.length + (_hasMore ? 1 : 0),
                        itemBuilder: (context, i) {
                          if (i >= topics.length) {
                            return const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            );
                          }
                          final topic = topics[i];
                          return TopicListTile(
                            key: ValueKey('fav-topic-${topic.tid ?? i}'),
                            topic: topic,
                            isSelected:
                                widget.isTwoPane &&
                                widget.selectedTid == topic.tid,
                            onTap: () => widget.onTap(topic, null),
                            onTapWithRect: (rect) => widget.onTap(topic, rect),
                            onLongPress: () => _showItemActions(topic),
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFolderBar(ColorScheme scheme) {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _folderChip('全部', null),
                _folderChip('默认', ''),
                for (final folder in _folders)
                  if (!folder.isDefault)
                    _folderChip(folder.name, folder.id),
              ],
            ),
          ),
          IconButton(
            tooltip: '管理收藏夹',
            onPressed: () => showManageFavoritesSheet(
              context: context,
              ref: ref,
              onChanged: () {
                _loadFolders();
                if (mounted) setState(_reload);
              },
            ),
            icon: const Icon(Icons.folder_shared_outlined),
          ),
        ],
      ),
    );
  }

  Widget _folderChip(String label, String? id) {
    final selected = _folderId == id;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) {
          if (_folderId == id) return;
          setState(() {
            _folderId = id;
            _reload();
          });
        },
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primaryContainer,
      ),
    );
  }

  Future<void> _showItemActions(Topic topic) async {
    final action = await showTopicActionSheet(
      context,
      topic,
      showFavourite: false,
      deleteLabel: '移出收藏夹',
    );
    if (!mounted || action == null) return;
    switch (action) {
      case TopicAction.delete:
        await _removeFavourite(topic);
      case TopicAction.favourite:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('该帖已在收藏夹中')),
        );
      case TopicAction.saveOffline:
      case TopicAction.block:
        await performTopicAction(action, topic);
    }
  }
}

class _HistoryTab extends ConsumerStatefulWidget {
  const _HistoryTab({
    this.selectedTid,
    required this.isTwoPane,
    required this.onTap,
  });

  final int? selectedTid;
  final bool isTwoPane;
  final void Function(TopicHistory history, Rect? sourceRect) onTap;

  @override
  ConsumerState<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<_HistoryTab>
    with TopicActionMixin<_HistoryTab> {
  late Future<List<TopicHistory>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = ref.read(topicRepositoryProvider).getTopicHistories();
  }

  Future<void> _deleteHistoryItem(TopicHistory item) async {
    final id = item.id;
    if (id == null) return;
    await ref.read(topicRepositoryProvider).deleteHistoryById(id);
    ref.invalidate(historyTopicIdsProvider);
    if (!mounted) return;
    setState(_reload);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已删除该条浏览历史')),
    );
  }

  Future<void> _showHistoryActions(TopicHistory item) async {
    final topic = Topic(
      tid: item.tid,
      fid: item.fid,
      subject: item.subject,
      author: item.author,
    );
    final action = await showTopicActionSheet(
      context,
      topic,
      deleteLabel: '删除历史',
    );
    if (!mounted || action == null) return;
    switch (action) {
      case TopicAction.delete:
        await _deleteHistoryItem(item);
      case TopicAction.favourite:
      case TopicAction.saveOffline:
      case TopicAction.block:
        await performTopicAction(action, topic);
    }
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
              child: Padding(
                padding: const EdgeInsets.only(right: 8, top: 2),
                child: TextButton.icon(
                  onPressed: () async {
                    await ref.read(topicRepositoryProvider).deleteAllHistory();
                    ref.invalidate(historyTopicIdsProvider);
                    if (!mounted) return;
                    setState(_reload);
                  },
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('清空历史'),
                ),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async => setState(_reload),
                child: ListView.builder(
                  physics: kAppBouncingScrollPhysics,
                  padding: const EdgeInsets.only(bottom: 84),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final item = list[i];
                    return _HistoryTopicCard(
                      key: ValueKey('history-topic-${item.id ?? item.tid}'),
                      item: item,
                      isSelected:
                          widget.isTwoPane && widget.selectedTid == item.tid,
                      onTapWithRect: (rect) => widget.onTap(item, rect),
                      onLongPress: () => _showHistoryActions(item),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HistoryTopicCard extends ConsumerWidget {
  const _HistoryTopicCard({
    super.key,
    required this.item,
    required this.isSelected,
    required this.onTapWithRect,
    required this.onLongPress,
  });

  final TopicHistory item;
  final bool isSelected;
  final ValueChanged<Rect?> onTapWithRect;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final listScale = ref.watch(
      settingsProvider.select((s) => s.listFontScale),
    );
    final baseTitleSize = textTheme.titleSmall?.fontSize ?? 14.0;
    final baseMetaSize = textTheme.bodySmall?.fontSize ?? 12.0;
    final subject = code_utils.unescapeHtml(item.subject);
    final rawAuthor = item.author?.trim();
    final hasAuthor = rawAuthor != null && rawAuthor.isNotEmpty;
    final authorName = hasAuthor ? getShowName(rawAuthor) : '';
    final timeStr = item.time != null
        ? code_utils.formatPostDate(item.time!)
        : '';

    return RepaintBoundary(
      child: Card(
        color: isSelected
            ? scheme.secondaryContainer.withValues(alpha: 0.55)
            : scheme.surfaceContainerLow,
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onTapWithRect(captureWidgetRect(context)),
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  subject,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall?.copyWith(
                    fontSize: baseTitleSize * listScale,
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                ),
                if (hasAuthor || timeStr.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (hasAuthor)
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
                              authorName,
                              style: textTheme.bodySmall?.copyWith(
                                fontSize:
                                    baseMetaSize * listScale.clamp(0.9, 1.25),
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      if (timeStr.isNotEmpty)
                        Text(
                          timeStr,
                          style: textTheme.bodySmall?.copyWith(
                            fontSize: baseMetaSize * listScale.clamp(0.9, 1.25),
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OfflineTab extends ConsumerStatefulWidget {
  const _OfflineTab({this.selectedTid, required this.onTap});

  final int? selectedTid;
  final void Function(SavedTopicRecord record, Rect? sourceRect) onTap;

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
    ref.invalidate(savedTopicIdsProvider);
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
          return const Center(child: Text('暂无离线帖子\n在帖子菜单或长按帖子选择「保存整帖」即可离线阅读'));
        }
        return RefreshIndicator(
          onRefresh: () async => setState(_reload),
          child: ListView.builder(
            physics: kAppBouncingScrollPhysics,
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
                child: Builder(
                  builder: (itemCtx) => Card(
                    color: widget.selectedTid == record.tid
                        ? scheme.secondaryContainer.withValues(alpha: 0.55)
                        : scheme.surfaceContainerLow,
                    margin: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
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
                              '${record.capped ? '（已达单次上限）' : ''}',
                          if (record.imageCount > 0) '${record.imageCount} 图',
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
                      onTap: () => widget.onTap(
                        record,
                        captureWidgetRect(itemCtx),
                      ),
                    ),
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


class _HupuSavedListTab extends ConsumerWidget {
  const _HupuSavedListTab({
    required this.isHistory,
    required this.selectedTid,
    required this.onTap,
  });

  final bool isHistory;
  final String? selectedTid;
  final ValueChanged<HupuSavedTopic> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = isHistory
        ? ref.watch(hupuHistoryProvider)
        : ref.watch(hupuFavouriteTopicsProvider);
    final scheme = Theme.of(context).colorScheme;

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isHistory ? Icons.history_outlined : Icons.bookmark_border,
                size: 48,
                color: scheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                isHistory ? '暂无虎扑浏览历史' : '暂无虎扑收藏帖子',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isHistory
                    ? '打开任意虎扑帖子后会自动记录在这里'
                    : '在虎扑帖子详情页点击右上角书签即可收藏',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.outline,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
          child: Row(
            children: [
              Text(
                isHistory ? '最近浏览 (${items.length})' : '本地收藏 (${items.length})',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () async {
                  if (isHistory) {
                    await ref.read(hupuHistoryProvider.notifier).clear();
                  } else {
                    await ref
                        .read(hupuFavouriteTopicsProvider.notifier)
                        .clear();
                  }
                },
                icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                label: const Text('清空'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 16),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final selected = selectedTid == item.tid;
              final textTheme = Theme.of(context).textTheme;
              final meta = [
                if (item.boardName != null && item.boardName!.isNotEmpty)
                  item.boardName!,
                if (item.author.isNotEmpty) item.author,
                if (isHistory && item.lastPage > 1) '读到第 ${item.lastPage} 页',
              ].join(' · ');

              return PressScale(
                style: AppPress.row,
                child: Card(
                  color: selected
                      ? scheme.secondaryContainer.withValues(alpha: 0.55)
                      : scheme.surfaceContainerLow,
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => onTap(item),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w500,
                                    height: 1.35,
                                  ),
                                ),
                                if (meta.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    meta,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: isHistory ? '删除记录' : '取消收藏',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.close,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                            onPressed: () {
                              if (isHistory) {
                                ref
                                    .read(hupuHistoryProvider.notifier)
                                    .remove(item.tid);
                              } else {
                                ref
                                    .read(hupuFavouriteTopicsProvider.notifier)
                                    .remove(item.tid);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}


class _HupuOfflineListTab extends ConsumerWidget {
  const _HupuOfflineListTab({
    required this.selectedTid,
    required this.onTap,
  });

  final String? selectedTid;
  final ValueChanged<HupuOfflineTopic> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(hupuOfflineTopicsProvider);
    final scheme = Theme.of(context).colorScheme;

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.offline_pin_outlined,
                size: 48,
                color: scheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                '暂无虎扑离线帖子',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '在虎扑帖子右上角菜单点击「保存整帖」即可离线留存',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.outline,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
          child: Row(
            children: [
              Text(
                '离线副本 (${items.length})',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () =>
                    ref.read(hupuOfflineTopicsProvider.notifier).clear(),
                icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                label: const Text('清空'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 16),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final record = items[index];
              final selected = selectedTid == record.tid;
              final textTheme = Theme.of(context).textTheme;
              final meta = [
                if (record.boardName != null && record.boardName!.isNotEmpty)
                  record.boardName!,
                '${record.pages.length} 页',
                '${record.replyCount} 回复',
                if (record.imageCount > 0) '${record.imageCount} 图',
              ].join(' · ');

              return PressScale(
                style: AppPress.row,
                child: Card(
                  color: selected
                      ? scheme.secondaryContainer.withValues(alpha: 0.55)
                      : scheme.surfaceContainerLow,
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => onTap(record),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.offline_pin_outlined,
                            size: 20,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  record.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w500,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  meta,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '删除离线帖子',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.close,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                            onPressed: () => ref
                                .read(hupuOfflineTopicsProvider.notifier)
                                .remove(record.tid),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
