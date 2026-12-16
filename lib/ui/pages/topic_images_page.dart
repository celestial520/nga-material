import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/page_transitions.dart';
import '../../core/thread_images.dart';
import '../../data/models/topic_detail.dart';
import '../../data/models/user.dart';
import '../../providers/app_providers.dart';
import 'photo_preview_page.dart';

/// 集中查看整帖全部图片（对标 Re:Source：支持拉取全帖分页、平铺/按楼层/按作者视图、
/// 作者筛选、大图左右滑动预览、定位楼层与批量保存到相册）。
class TopicImagesPage extends ConsumerStatefulWidget {
  const TopicImagesPage({
    super.key,
    required this.tid,
    required this.subject,
    required this.initialPages,
    required this.maxPage,
    this.onlyAuthorId,
    this.opAuthorId,
    this.offline = false,
  });

  final int tid;
  final String subject;
  final Map<int, TopicDetailData> initialPages;
  final int maxPage;
  final int? onlyAuthorId;
  final int? opAuthorId;
  final bool offline;

  @override
  ConsumerState<TopicImagesPage> createState() => _TopicImagesPageState();
}

class _TopicImagesPageState extends ConsumerState<TopicImagesPage> {
  late final Map<int, TopicDetailData> _pages;
  late int _maxPage;
  ThreadImagesViewMode _viewMode = ThreadImagesViewMode.grid;
  int? _selectedAuthorId;

  bool _fetchingAll = false;
  bool _cancelFetch = false;
  int _fetchDone = 0;
  int _fetchTotal = 0;

  bool _savingBatch = false;
  bool _cancelBatch = false;

  @override
  void initState() {
    super.initState();
    _pages = Map<int, TopicDetailData>.of(widget.initialPages);
    _maxPage = widget.maxPage.clamp(1, 9999);
    _selectedAuthorId = widget.onlyAuthorId;
  }

  @override
  void dispose() {
    _cancelFetch = true;
    _cancelBatch = true;
    super.dispose();
  }

  bool get _hasMissingPages {
    if (widget.offline) return false;
    for (var p = 1; p <= _maxPage; p++) {
      if (!_pages.containsKey(p)) return true;
    }
    return false;
  }

  Future<void> _fetchAllPages() async {
    if (_fetchingAll || widget.offline) return;
    final missing = <int>[
      for (var p = 1; p <= _maxPage; p++)
        if (!_pages.containsKey(p)) p,
    ];
    if (missing.isEmpty) return;

    setState(() {
      _fetchingAll = true;
      _cancelFetch = false;
      _fetchDone = 0;
      _fetchTotal = missing.length;
    });

    final repo = ref.read(topicRepositoryProvider);
    var failedCount = 0;
    for (final page in missing) {
      if (_cancelFetch || !mounted) break;
      try {
        final data = await repo.getTopicDetail(
          widget.tid,
          page,
          authorId: widget.onlyAuthorId,
        );
        if (_cancelFetch || !mounted) break;
        setState(() {
          _pages[page] = data;
          if (data.maxPage > _maxPage) {
            _maxPage = data.maxPage;
          }
          _fetchDone++;
        });
      } catch (_) {
        failedCount++;
        if (mounted) {
          setState(() => _fetchDone++);
        }
      }
    }

    if (!mounted) return;
    setState(() => _fetchingAll = false);
    if (failedCount > 0 && !_cancelFetch) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('有 $failedCount 页加载失败，已展示其余楼层图片')),
      );
    }
  }

  ({List<ThreadImageItem> all, List<ThreadImageItem> filtered})
  _collectImages() {
    final sortedPages = _pages.keys.toList()..sort();
    final users = <String, User>{};
    final replies = <Reply>[];
    final seenPids = <int>{};
    final blockMatcher = ref.watch(blockMatcherProvider);

    for (final p in sortedPages) {
      final data = _pages[p]!;
      users.addAll(data.userList);
      for (final r in data.replyList.values) {
        final pid = r.pid;
        if (pid != null && !seenPids.add(pid)) continue;
        final username = r.authorId != null
            ? users['${r.authorId}']?.username
            : null;
        if (blockMatcher.matchesReply(r, username: username)) continue;
        replies.add(r);
      }
    }
    replies.sort((a, b) => (a.lou ?? 0).compareTo(b.lou ?? 0));

    final baseUrl = ref.watch(
      settingsProvider.select((s) => s.baseUrlPreset.url),
    );
    final all = extractImagesFromReplies(
      replies,
      users: users,
      baseUrl: baseUrl,
    );
    final filtered = _selectedAuthorId == null
        ? all
        : all.where((e) => e.authorId == _selectedAuthorId).toList();
    return (all: all, filtered: filtered);
  }

  void _openPreview(List<ThreadImageItem> items, ThreadImageItem target) {
    final index = items.indexOf(target);
    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => PhotoPreviewPage.gallery(
          items: items,
          initialIndex: index < 0 ? 0 : index,
          onJumpToPid: (pid) {
            if (mounted) Navigator.of(context).pop<int>(pid);
          },
        ),
      ),
    );
  }

  Future<void> _saveAllImages(List<ThreadImageItem> items) async {
    if (_savingBatch || items.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!await Gal.hasPermission()) {
        final granted = await Gal.requestPermission();
        if (!granted) throw Exception('未获得相册写入权限');
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('保存失败: $e')));
      return;
    }

    setState(() {
      _savingBatch = true;
      _cancelBatch = false;
    });

    var done = 0;
    var okCount = 0;
    final total = items.length;

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          Future.microtask(() async {
            if (done > 0 || _cancelBatch) return;
            final dio = Dio();
            for (var i = 0; i < total; i++) {
              if (_cancelBatch) break;
              try {
                final resp = await dio.get<List<int>>(
                  items[i].url,
                  options: Options(responseType: ResponseType.bytes),
                );
                final bytes = resp.data;
                if (bytes != null && bytes.isNotEmpty) {
                  await Gal.putImageBytes(
                    Uint8List.fromList(bytes),
                    name: 'nga_${widget.tid}_${items[i].lou}_$i',
                  );
                  okCount++;
                }
              } catch (_) {}
              done = i + 1;
              if (dialogCtx.mounted) setDialogState(() {});
            }
            if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
          });

          return AlertDialog(
            title: const Text('批量保存图片'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('正在保存 $done / $total 张图片...'),
                const SizedBox(height: 12),
                LinearProgressIndicator(value: total > 0 ? done / total : 0),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  _cancelBatch = true;
                  Navigator.of(dialogCtx).pop();
                },
                child: const Text('取消'),
              ),
            ],
          );
        },
      ),
    );

    if (!mounted) return;
    setState(() => _savingBatch = false);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          _cancelBatch
              ? '已取消保存（已保存 $okCount 张）'
              : '已保存 $okCount / $total 张图片到相册',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final collected = _collectImages();
    final allImages = collected.all;
    final images = collected.filtered;

    // 统计各作者图片数量，供横向作者筛选条使用。
    final authorCounts = <int, ({String name, int count})>{};
    for (final item in allImages) {
      final uid = item.authorId;
      if (uid == null) continue;
      final prev = authorCounts[uid];
      authorCounts[uid] = (
        name: prev?.name ?? item.authorName,
        count: (prev?.count ?? 0) + 1,
      );
    }
    final sortedAuthors = authorCounts.entries.toList()
      ..sort((a, b) => b.value.count.compareTo(a.value.count));

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '全部图片 (${images.length})',
              style: const TextStyle(fontSize: 17),
            ),
            if (widget.subject.isNotEmpty)
              Text(
                widget.subject,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: [
          if (images.isNotEmpty)
            IconButton(
              tooltip: '保存全部图片到相册',
              onPressed: _savingBatch ? null : () => _saveAllImages(images),
              icon: const Icon(Icons.download_for_offline_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          _buildTopStatusBar(scheme, textTheme, allImages.length),
          _buildModeAndAuthorBar(
            scheme,
            allImages.length,
            sortedAuthors,
          ),
          const Divider(height: 1),
          Expanded(
            child: images.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.photo_library_outlined,
                          size: 48,
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _hasMissingPages
                              ? '已加载楼层暂无图片，可点击上方「加载全帖」'
                              : '当前帖子暂无图片',
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  )
                : switch (_viewMode) {
                    ThreadImagesViewMode.grid => _buildGridView(images, scheme),
                    ThreadImagesViewMode.byFloor =>
                      _buildGroupedByFloorView(images, scheme, textTheme),
                    ThreadImagesViewMode.byAuthor =>
                      _buildGroupedByAuthorView(images, scheme, textTheme),
                  },
          ),
        ],
      ),
    );
  }

  Widget _buildTopStatusBar(
    ColorScheme scheme,
    TextTheme textTheme,
    int totalCount,
  ) {
    final showBar = _fetchingAll || _hasMissingPages;
    if (!showBar) return const SizedBox.shrink();
    return Container(
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _fetchingAll
                      ? '正在加载全帖分页 ($_fetchDone/$_fetchTotal) · 已发现 $totalCount 张图'
                      : '当前已加载 ${_pages.length}/$_maxPage 页 · 共 $totalCount 张图',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (_fetchingAll)
                TextButton(
                  onPressed: () => setState(() => _cancelFetch = true),
                  child: const Text('停止'),
                )
              else
                FilledButton.tonal(
                  onPressed: _fetchAllPages,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('加载全帖'),
                ),
            ],
          ),
          if (_fetchingAll) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: _fetchTotal > 0 ? _fetchDone / _fetchTotal : null,
                minHeight: 4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModeAndAuthorBar(
    ColorScheme scheme,
    int totalCount,
    List<MapEntry<int, ({String name, int count})>> sortedAuthors,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<ThreadImagesViewMode>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            segments: const [
              ButtonSegment(
                value: ThreadImagesViewMode.grid,
                icon: Icon(Icons.grid_view, size: 16),
                label: Text('平铺'),
              ),
              ButtonSegment(
                value: ThreadImagesViewMode.byFloor,
                icon: Icon(Icons.view_agenda_outlined, size: 16),
                label: Text('按楼层'),
              ),
              ButtonSegment(
                value: ThreadImagesViewMode.byAuthor,
                icon: Icon(Icons.person_outline, size: 16),
                label: Text('按作者'),
              ),
            ],
            selected: {_viewMode},
            onSelectionChanged: (set) {
              setState(() => _viewMode = set.first);
            },
          ),
          if (sortedAuthors.length > 1) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text('全部 ($totalCount)'),
                      selected: _selectedAuthorId == null,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) =>
                          setState(() => _selectedAuthorId = null),
                    ),
                  ),
                  for (final entry in sortedAuthors)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(
                          '${entry.key == widget.opAuthorId ? '楼主·' : ''}${entry.value.name} (${entry.value.count})',
                        ),
                        selected: _selectedAuthorId == entry.key,
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() {
                          _selectedAuthorId = _selectedAuthorId == entry.key
                              ? null
                              : entry.key;
                        }),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  int _gridColumns(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 900) return 5;
    if (width >= 600) return 4;
    return 3;
  }

  Widget _buildGridView(List<ThreadImageItem> images, ColorScheme scheme) {
    final cols = _gridColumns(context);
    return GridView.builder(
      padding: const EdgeInsets.all(8),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        crossAxisSpacing: 6,
        mainAxisSpacing: 6,
      ),
      itemCount: images.length,
      itemBuilder: (context, index) {
        final item = images[index];
        return _ImageTile(
          item: item,
          badgeText: '#${item.lou}',
          onTap: () => _openPreview(images, item),
        );
      },
    );
  }

  Widget _buildGroupedByFloorView(
    List<ThreadImageItem> images,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    // 按 (lou, pid) 保序分组。
    final groups = <({int lou, int? pid, String author, List<ThreadImageItem> items})>[];
    final keyToIdx = <String, int>{};
    for (final item in images) {
      final key = '${item.lou}:${item.pid ?? ''}';
      final idx = keyToIdx[key];
      if (idx == null) {
        keyToIdx[key] = groups.length;
        groups.add((
          lou: item.lou,
          pid: item.pid,
          author: item.authorName,
          items: [item],
        ));
      } else {
        groups[idx].items.add(item);
      }
    }

    final cols = _gridColumns(context);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final g = groups[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '#${g.lou}',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${g.author} · ${g.items.length} 张',
                      style: textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (g.pid != null)
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).pop<int>(g.pid!),
                      icon: const Icon(Icons.my_location_outlined, size: 16),
                      label: const Text('定位楼层'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
            ),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
              ),
              itemCount: g.items.length,
              itemBuilder: (_, i) => _ImageTile(
                item: g.items[i],
                onTap: () => _openPreview(images, g.items[i]),
              ),
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  Widget _buildGroupedByAuthorView(
    List<ThreadImageItem> images,
    ColorScheme scheme,
    TextTheme textTheme,
  ) {
    final groups = <({int? authorId, String author, List<ThreadImageItem> items})>[];
    final keyToIdx = <String, int>{};
    for (final item in images) {
      final key = '${item.authorId ?? item.authorName}';
      final idx = keyToIdx[key];
      if (idx == null) {
        keyToIdx[key] = groups.length;
        groups.add((
          authorId: item.authorId,
          author: item.authorName,
          items: [item],
        ));
      } else {
        groups[idx].items.add(item);
      }
    }
    groups.sort((a, b) => b.items.length.compareTo(a.items.length));

    final cols = _gridColumns(context);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final g = groups[index];
        final isOp =
            widget.opAuthorId != null && g.authorId == widget.opAuthorId;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${isOp ? '[楼主] ' : ''}${g.author}',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${g.items.length} 张',
                    style: textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
              ),
              itemCount: g.items.length,
              itemBuilder: (_, i) => _ImageTile(
                item: g.items[i],
                badgeText: '#${g.items[i].lou}',
                onTap: () => _openPreview(images, g.items[i]),
              ),
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }
}

class _ImageTile extends StatelessWidget {
  const _ImageTile({
    required this.item,
    required this.onTap,
    this.badgeText,
  });

  final ThreadImageItem item;
  final VoidCallback onTap;
  final String? badgeText;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Material(
        color: scheme.surfaceContainerHigh,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CachedNetworkImage(
                imageUrl: item.url,
                memCacheWidth: 480,
                fit: BoxFit.cover,
                placeholder: (_, _) => Container(
                  color: scheme.surfaceContainerHigh,
                  alignment: Alignment.center,
                  child: const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                errorWidget: (_, _, _) => const Center(
                  child: Icon(Icons.broken_image_outlined),
                ),
              ),
              if (badgeText != null)
                Positioned(
                  right: 5,
                  bottom: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badgeText!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
