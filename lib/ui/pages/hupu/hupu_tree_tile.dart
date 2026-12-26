import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

import '../../../core/page_transitions.dart';
import '../../../data/hupu/hupu_models.dart';
import '../../../data/hupu/hupu_parser.dart';
import '../../../data/hupu/hupu_tree_builder.dart';
import '../../../providers/app_providers.dart';

/// 虎扑脉络树单行容器（视觉与 NGA `ThreadedTreeTile` 保持完全一致：连续分支竖线、圆角拐角与实心圆点）。
class HupuThreadedTreeTile extends StatelessWidget {
  const HupuThreadedTreeTile({
    super.key,
    required this.node,
    required this.child,
  });

  final HupuThreadedNode node;
  final Widget child;

  static const double _leftMargin = 14.0;
  static const double _gutterStep = 18.0;
  static const double _dotRadius = 3.5;

  double get _contentLeftPadding {
    if (node.depth == 0) {
      return _leftMargin + 12.0;
    }
    return _leftMargin +
        node.depth * _gutterStep +
        (node.hasChildren ? 11.0 : 9.0);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lineColor = scheme.outlineVariant.withValues(alpha: 0.92);
    final dotColor = scheme.outline.withValues(alpha: 0.68);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          painter: _HupuTreeGutterPainter(
            depth: node.depth,
            hasChildren: node.hasChildren,
            isLastSibling: node.isLastSibling,
            ancestorHasMore: node.ancestorHasMore,
            lineColor: lineColor,
            dotColor: dotColor,
            leftMargin: _leftMargin,
            gutterStep: _gutterStep,
            dotRadius: _dotRadius,
          ),
          child: Padding(
            padding: EdgeInsets.only(left: _contentLeftPadding),
            child: child,
          ),
        ),
        if (node.isLastInTree)
          Divider(
            height: 1,
            thickness: 0.6,
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
      ],
    );
  }
}

class _HupuTreeGutterPainter extends CustomPainter {
  const _HupuTreeGutterPainter({
    required this.depth,
    required this.hasChildren,
    required this.isLastSibling,
    required this.ancestorHasMore,
    required this.lineColor,
    required this.dotColor,
    required this.leftMargin,
    required this.gutterStep,
    required this.dotRadius,
  });

  final int depth;
  final bool hasChildren;
  final bool isLastSibling;
  final List<bool> ancestorHasMore;
  final Color lineColor;
  final Color dotColor;
  final double leftMargin;
  final double gutterStep;
  final double dotRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final dotPaint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;

    const anchorY = 26.0;

    for (var level = 0; level < ancestorHasMore.length; level++) {
      if (!ancestorHasMore[level]) continue;
      final x = leftMargin + level * gutterStep;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
    }

    if (depth == 0) {
      final rootX = leftMargin;
      if (hasChildren) {
        canvas.drawCircle(Offset(rootX, anchorY), dotRadius, dotPaint);
        canvas.drawLine(
          Offset(rootX, anchorY + dotRadius + 1),
          Offset(rootX, size.height),
          linePaint,
        );
      }
      return;
    }

    final parentX = leftMargin + (depth - 1) * gutterStep;
    final myX = leftMargin + depth * gutterStep;
    const cornerRadius = 8.0;

    final path = Path()
      ..moveTo(parentX, 0)
      ..lineTo(parentX, anchorY - cornerRadius)
      ..quadraticBezierTo(
        parentX,
        anchorY,
        parentX + cornerRadius,
        anchorY,
      )
      ..lineTo(myX - (hasChildren ? dotRadius + 2 : 2), anchorY);
    canvas.drawPath(path, linePaint);

    if (!isLastSibling) {
      canvas.drawLine(
        Offset(parentX, anchorY - cornerRadius),
        Offset(parentX, size.height),
        linePaint,
      );
    }

    if (hasChildren) {
      canvas.drawCircle(Offset(myX, anchorY), dotRadius, dotPaint);
      canvas.drawLine(
        Offset(myX, anchorY + dotRadius + 1),
        Offset(myX, size.height),
        linePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HupuTreeGutterPainter oldDelegate) {
    return depth != oldDelegate.depth ||
        hasChildren != oldDelegate.hasChildren ||
        isLastSibling != oldDelegate.isLastSibling ||
        lineColor != oldDelegate.lineColor ||
        dotColor != oldDelegate.dotColor ||
        ancestorHasMore.length != oldDelegate.ancestorHasMore.length;
  }
}

enum _HupuGalleryViewMode { grid, byFloor }

/// 虎扑全贴图集页（全面对标 NGA `TopicImagesPage`：
/// 支持平铺网格 / 按楼层分组切换、只看楼主筛选、拉取剩余页图片、批量保存到相册、
/// 大图 PhotoView 预览与点击定位回原楼层）。
class HupuImageGalleryPage extends ConsumerStatefulWidget {
  const HupuImageGalleryPage({
    super.key,
    required this.title,
    required this.images,
    this.tid,
    this.opAuthor,
    this.loadedPage = 1,
    this.maxPage = 1,
  });

  final String title;
  final List<HupuImageItem> images;
  final String? tid;
  final String? opAuthor;
  final int loadedPage;
  final int maxPage;

  @override
  ConsumerState<HupuImageGalleryPage> createState() =>
      _HupuImageGalleryPageState();
}

class _HupuImageGalleryPageState extends ConsumerState<HupuImageGalleryPage> {
  late List<HupuImageItem> _allImages;
  late int _loadedPage;
  late int _maxPage;
  _HupuGalleryViewMode _viewMode = _HupuGalleryViewMode.grid;
  bool _onlyOp = false;

  bool _fetchingAll = false;
  bool _cancelFetch = false;
  int _fetchDone = 0;
  int _fetchTotal = 0;

  bool _savingBatch = false;
  bool _cancelBatch = false;

  @override
  void initState() {
    super.initState();
    _allImages = List<HupuImageItem>.of(widget.images);
    _loadedPage = widget.loadedPage;
    _maxPage = widget.maxPage;
  }

  @override
  void dispose() {
    _cancelFetch = true;
    _cancelBatch = true;
    super.dispose();
  }

  bool get _hasMissingPages =>
      widget.tid != null && widget.tid!.isNotEmpty && _loadedPage < _maxPage;

  List<HupuImageItem> get _filteredImages {
    if (!_onlyOp) return _allImages;
    final op = widget.opAuthor?.trim();
    if (op == null || op.isEmpty) return _allImages;
    return _allImages
        .where((e) => e.floorLabel == '主贴' || e.author.trim() == op)
        .toList(growable: false);
  }

  Future<void> _fetchRemainingPages() async {
    if (_fetchingAll || !_hasMissingPages) return;
    final tid = widget.tid!;
    final missing = [for (var p = _loadedPage + 1; p <= _maxPage; p++) p];
    if (missing.isEmpty) return;

    setState(() {
      _fetchingAll = true;
      _cancelFetch = false;
      _fetchDone = 0;
      _fetchTotal = missing.length;
    });

    final repo = ref.read(hupuRepositoryProvider);
    final seenUrls = {for (final item in _allImages) item.url};
    var failed = 0;

    for (final page in missing) {
      if (_cancelFetch || !mounted) break;
      try {
        final data = await repo.fetchTopicDetail(tid, page: page);
        if (_cancelFetch || !mounted) break;
        final added = <HupuImageItem>[];
        for (final r in data.replies) {
          for (final url in HupuParser.extractImageUrls(r.contentHtml)) {
            if (seenUrls.add(url)) {
              added.add(
                HupuImageItem(
                  url: url,
                  author: r.author,
                  floorLabel: r.floor != null ? '#${r.floor}' : '回复',
                  pid: r.pid,
                ),
              );
            }
          }
        }
        setState(() {
          _allImages = [..._allImages, ...added];
          if (page > _loadedPage) _loadedPage = page;
          if (data.maxPage > _maxPage) _maxPage = data.maxPage;
          _fetchDone++;
        });
      } catch (_) {
        failed++;
        if (mounted) setState(() => _fetchDone++);
      }
    }

    if (!mounted) return;
    setState(() => _fetchingAll = false);
    if (failed > 0 && !_cancelFetch) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('有 $failed 页拉取失败，已展示其余楼层图片')),
      );
    }
  }

  Future<void> _saveAllImages(List<HupuImageItem> items) async {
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
    var started = false;
    var dialogClosed = false;
    final total = items.length;

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          if (!started) {
            started = true;
            Future.microtask(() async {
              final dio = Dio();
              try {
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
                        name: 'hupu_${widget.tid ?? 'img'}_$i',
                      );
                      okCount++;
                    }
                  } catch (_) {}
                  done = i + 1;
                  if (!dialogClosed && dialogCtx.mounted) {
                    setDialogState(() {});
                  }
                }
              } finally {
                dio.close();
              }
              if (!dialogClosed && dialogCtx.mounted) {
                dialogClosed = true;
                Navigator.of(dialogCtx).pop();
              }
            });
          }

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
                  if (!dialogClosed && dialogCtx.mounted) {
                    dialogClosed = true;
                    Navigator.of(dialogCtx).pop();
                  }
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
              ? '已取消保存，已保存 $okCount 张图片到相册'
              : '已保存 $okCount / $total 张图片到相册',
        ),
      ),
    );
  }

  void _openPreview(List<HupuImageItem> items, int index) {
    Navigator.of(context).push(
      SpringOptionPageRoute<void>(
        builder: (_) => HupuFullScreenImagePage(
          images: items,
          initialIndex: index,
          onJumpToPid: (pid) {
            if (mounted) Navigator.of(context).pop<String>(pid);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _filteredImages;
    final hasOp = widget.opAuthor != null && widget.opAuthor!.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text('全贴图集 (${items.length})'),
        actions: [
          if (_hasMissingPages)
            IconButton(
              tooltip: _fetchingAll ? '取消拉取全帖图片' : '拉取全帖其余页图片',
              onPressed: _fetchingAll
                  ? () => setState(() => _cancelFetch = true)
                  : _fetchRemainingPages,
              icon: _fetchingAll
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_download_outlined),
            ),
          if (items.isNotEmpty)
            IconButton(
              tooltip: '批量保存到相册',
              onPressed: _savingBatch ? null : () => _saveAllImages(items),
              icon: const Icon(Icons.download_outlined),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_fetchingAll)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '正在拉取剩余页图片 ($_fetchDone / $_fetchTotal)…',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                    value: _fetchTotal > 0 ? _fetchDone / _fetchTotal : null,
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('平铺'),
                  selected: _viewMode == _HupuGalleryViewMode.grid,
                  onSelected: (_) =>
                      setState(() => _viewMode = _HupuGalleryViewMode.grid),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('按楼层'),
                  selected: _viewMode == _HupuGalleryViewMode.byFloor,
                  onSelected: (_) =>
                      setState(() => _viewMode = _HupuGalleryViewMode.byFloor),
                ),
                if (hasOp) ...[
                  const SizedBox(width: 8),
                  FilterChip(
                    label: const Text('只看楼主'),
                    selected: _onlyOp,
                    onSelected: (v) => setState(() => _onlyOp = v),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      _onlyOp ? '楼主当前暂无图片' : '当前已加载楼层中没有图片',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  )
                : _viewMode == _HupuGalleryViewMode.grid
                ? _buildGrid(items, scheme)
                : _buildGroupedByFloor(items, scheme),
          ),
        ],
      ),
    );
  }

  Widget _buildGrid(List<HupuImageItem> items, ColorScheme scheme) {
    return GridView.builder(
      padding: const EdgeInsets.all(10),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 180,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.92,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) => _buildThumb(
        items[index],
        scheme,
        onTap: () => _openPreview(items, index),
      ),
    );
  }

  Widget _buildGroupedByFloor(List<HupuImageItem> items, ColorScheme scheme) {
    final groups = <String, List<HupuImageItem>>{};
    for (final item in items) {
      final key = '${item.floorLabel} · ${item.author}';
      groups.putIfAbsent(key, () => []).add(item);
    }
    final entries = groups.entries.toList(growable: false);

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      itemCount: entries.length,
      itemBuilder: (context, groupIndex) {
        final entry = entries[groupIndex];
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${entry.key} (${entry.value.length})',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 160,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.92,
                ),
                itemCount: entry.value.length,
                itemBuilder: (_, idx) {
                  final target = entry.value[idx];
                  final flatIdx = items.indexOf(target);
                  return _buildThumb(
                    target,
                    scheme,
                    showBadge: false,
                    onTap: () => _openPreview(items, flatIdx < 0 ? 0 : flatIdx),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildThumb(
    HupuImageItem item,
    ColorScheme scheme, {
    required VoidCallback onTap,
    bool showBadge = true,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CachedNetworkImage(
              imageUrl: item.url,
              fit: BoxFit.cover,
              placeholder: (_, _) => Container(
                color: scheme.surfaceContainerHighest,
                alignment: Alignment.center,
                child: const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              errorWidget: (_, _, _) => Container(
                color: scheme.surfaceContainerHighest,
                alignment: Alignment.center,
                child: Icon(
                  Icons.broken_image_outlined,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (showBadge)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  color: Colors.black54,
                  child: Text(
                    '${item.floorLabel} · ${item.author}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 虎扑全屏大图预览页（全面对标 NGA `PhotoPreviewPage`：
/// PhotoViewGallery 流畅缩放滑动 + 保存到相册 + 定位到原楼层）。
class HupuFullScreenImagePage extends StatefulWidget {
  const HupuFullScreenImagePage({
    super.key,
    required this.images,
    required this.initialIndex,
    this.onJumpToPid,
  });

  final List<HupuImageItem> images;
  final int initialIndex;
  final void Function(String pid)? onJumpToPid;

  @override
  State<HupuFullScreenImagePage> createState() =>
      _HupuFullScreenImagePageState();
}

class _HupuFullScreenImagePageState extends State<HupuFullScreenImagePage> {
  late final PageController _pageCtrl;
  late int _currentIndex;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, widget.images.length - 1);
    _pageCtrl = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveCurrentImage() async {
    if (_saving) return;
    final url = widget.images[_currentIndex].url;
    setState(() => _saving = true);
    try {
      if (!await Gal.hasPermission()) {
        final granted = await Gal.requestPermission();
        if (!granted) throw Exception('未获得相册写入权限');
      }
      final resp = await Dio().get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = resp.data;
      if (bytes == null || bytes.isEmpty) {
        throw Exception('下载图片为空');
      }
      await Gal.putImageBytes(
        Uint8List.fromList(bytes),
        name: 'hupu_${DateTime.now().millisecondsSinceEpoch}',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('图片已保存到相册')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.images[_currentIndex];
    final canJump =
        current.pid != null &&
        current.pid!.isNotEmpty &&
        widget.onJumpToPid != null;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black54,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_currentIndex + 1} / ${widget.images.length}',
              style: const TextStyle(fontSize: 16),
            ),
            Text(
              '${current.floorLabel} · ${current.author}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          if (canJump)
            IconButton(
              tooltip: '定位到该楼层',
              onPressed: () {
                final pid = current.pid!;
                Navigator.of(context).pop();
                widget.onJumpToPid!(pid);
              },
              icon: const Icon(Icons.my_location_outlined),
            ),
          IconButton(
            tooltip: '保存到相册',
            onPressed: _saving ? null : _saveCurrentImage,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: PhotoViewGallery.builder(
        pageController: _pageCtrl,
        itemCount: widget.images.length,
        onPageChanged: (idx) => setState(() => _currentIndex = idx),
        loadingBuilder: (_, _) =>
            const Center(child: CircularProgressIndicator()),
        builder: (context, index) {
          final item = widget.images[index];
          return PhotoViewGalleryPageOptions(
            imageProvider: CachedNetworkImageProvider(item.url),
            minScale: PhotoViewComputedScale.contained,
            maxScale: PhotoViewComputedScale.covered * 4,
            errorBuilder: (_, _, _) => const Center(
              child: Icon(
                Icons.broken_image_outlined,
                color: Colors.white54,
                size: 48,
              ),
            ),
          );
        },
      ),
    );
  }
}
