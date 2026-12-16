import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

import '../../core/thread_images.dart';

class PhotoPreviewPage extends StatefulWidget {
  const PhotoPreviewPage({
    super.key,
    required this.imageUrl,
  }) : items = null,
       initialIndex = 0,
       onJumpToPid = null;

  const PhotoPreviewPage.gallery({
    super.key,
    required List<ThreadImageItem> this.items,
    this.initialIndex = 0,
    this.onJumpToPid,
  }) : imageUrl = '';

  final String imageUrl;
  final List<ThreadImageItem>? items;
  final int initialIndex;
  final void Function(int pid)? onJumpToPid;

  @override
  State<PhotoPreviewPage> createState() => _PhotoPreviewPageState();
}

class _PhotoPreviewPageState extends State<PhotoPreviewPage> {
  late final PageController? _pageCtrl;
  late int _currentIndex;
  bool _saving = false;

  bool get _isGallery => widget.items != null && widget.items!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final items = widget.items;
    if (items != null && items.isNotEmpty) {
      _currentIndex = widget.initialIndex.clamp(0, items.length - 1);
      _pageCtrl = PageController(initialPage: _currentIndex);
    } else {
      _currentIndex = 0;
      _pageCtrl = null;
    }
  }

  @override
  void dispose() {
    _pageCtrl?.dispose();
    super.dispose();
  }

  String get _activeUrl =>
      _isGallery ? widget.items![_currentIndex].url : widget.imageUrl;

  ThreadImageItem? get _activeItem =>
      _isGallery ? widget.items![_currentIndex] : null;

  Future<void> _saveImage() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (!await Gal.hasPermission()) {
        final granted = await Gal.requestPermission();
        if (!granted) {
          throw Exception('未获得相册写入权限');
        }
      }
      final resp = await Dio().get<List<int>>(
        _activeUrl,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = resp.data;
      if (bytes == null || bytes.isEmpty) {
        throw Exception('下载图片为空');
      }
      await Gal.putImageBytes(
        Uint8List.fromList(bytes),
        name: 'nga_${DateTime.now().millisecondsSinceEpoch}',
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图片已保存到相册')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeItem = _activeItem;
    final canJump =
        activeItem?.pid != null && widget.onJumpToPid != null;
    final dscp = activeItem?.dscp?.trim() ?? '';

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black54,
        foregroundColor: Colors.white,
        title: _isGallery
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_currentIndex + 1} / ${widget.items!.length}',
                    style: const TextStyle(fontSize: 16),
                  ),
                  Text(
                    '#${activeItem!.lou} · ${activeItem.authorName}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white70,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              )
            : const Text('图片预览'),
        actions: [
          if (canJump)
            IconButton(
              tooltip: '定位到该楼层',
              onPressed: () {
                final pid = activeItem!.pid!;
                Navigator.of(context).pop();
                widget.onJumpToPid!(pid);
              },
              icon: const Icon(Icons.my_location_outlined),
            ),
          IconButton(
            tooltip: '保存到相册',
            onPressed: _saving ? null : _saveImage,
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
      body: Stack(
        children: [
          if (_isGallery)
            PhotoViewGallery.builder(
              pageController: _pageCtrl,
              itemCount: widget.items!.length,
              onPageChanged: (index) => setState(() => _currentIndex = index),
              loadingBuilder: (_, _) =>
                  const Center(child: CircularProgressIndicator()),
              builder: (context, index) {
                final item = widget.items![index];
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
            )
          else
            PhotoView(
              imageProvider: CachedNetworkImageProvider(widget.imageUrl),
              minScale: PhotoViewComputedScale.contained,
              maxScale: PhotoViewComputedScale.covered * 4,
              loadingBuilder: (_, _) =>
                  const Center(child: CircularProgressIndicator()),
              errorBuilder: (_, _, _) => const Center(
                child: Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white54,
                  size: 48,
                ),
              ),
            ),
          if (dscp.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Container(
                  color: Colors.black54,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Text(
                    dscp,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
