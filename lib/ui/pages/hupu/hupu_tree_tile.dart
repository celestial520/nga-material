import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/hupu/hupu_models.dart';
import '../../../data/hupu/hupu_tree_builder.dart';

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
        if (node.depth == 0 && !node.hasChildren)
          Divider(
            height: 1,
            thickness: 0.6,
            indent: _leftMargin,
            endIndent: _leftMargin,
            color: scheme.outlineVariant.withValues(alpha: 0.35),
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

/// 虎扑全贴图集页（支持网格浏览与双指缩放全屏看图）。
class HupuImageGalleryPage extends StatelessWidget {
  const HupuImageGalleryPage({
    super.key,
    required this.title,
    required this.images,
  });

  final String title;
  final List<HupuImageItem> images;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('全贴图集 (${images.length})'),
      ),
      body: images.isEmpty
          ? Center(
              child: Text(
                '当前已加载楼层中没有图片',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(10),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 0.92,
              ),
              itemCount: images.length,
              itemBuilder: (context, index) {
                final item = images[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => HupuFullScreenImagePage(
                          images: images,
                          initialIndex: index,
                        ),
                      ),
                    );
                  },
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
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// 虎扑全屏双指缩放看图页。
class HupuFullScreenImagePage extends StatefulWidget {
  const HupuFullScreenImagePage({
    super.key,
    required this.images,
    required this.initialIndex,
  });

  final List<HupuImageItem> images;
  final int initialIndex;

  @override
  State<HupuFullScreenImagePage> createState() =>
      _HupuFullScreenImagePageState();
}

class _HupuFullScreenImagePageState extends State<HupuFullScreenImagePage> {
  late final PageController _pageCtrl;
  late int _currentIndex;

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

  @override
  Widget build(BuildContext context) {
    final current = widget.images[_currentIndex];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text(
          '${_currentIndex + 1} / ${widget.images.length} · ${current.floorLabel}',
          style: const TextStyle(fontSize: 15),
        ),
      ),
      body: PageView.builder(
        controller: _pageCtrl,
        itemCount: widget.images.length,
        onPageChanged: (idx) => setState(() => _currentIndex = idx),
        itemBuilder: (context, index) {
          final item = widget.images[index];
          return InteractiveViewer(
            minScale: 0.8,
            maxScale: 4.0,
            child: Center(
              child: CachedNetworkImage(
                imageUrl: item.url,
                fit: BoxFit.contain,
                placeholder: (_, _) => const CircularProgressIndicator(
                  color: Colors.white70,
                ),
                errorWidget: (_, _, _) => const Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white54,
                  size: 40,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
