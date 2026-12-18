import 'package:material_ui/material_ui.dart';

import '../../parser/thread_tree_builder.dart';

/// RE 风格脉络视图顶部提示条（左侧「脉络视图」标识，右侧「退出」胶囊按钮）。
class ThreadedTreeBanner extends StatelessWidget {
  const ThreadedTreeBanner({super.key, required this.onExit});

  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.45),
            width: 0.6,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.account_tree_outlined,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Text(
            '脉络视图',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
              fontSize: 13.5,
            ),
          ),
          const Spacer(),
          Material(
            color: scheme.secondaryContainer.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onExit,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Text(
                  '退出',
                  style: textTheme.labelMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// RE 风格脉络树单行容器：在左侧绘制连续分支竖线、圆角拐角与实心圆点节点。
class ThreadedTreeTile extends StatelessWidget {
  const ThreadedTreeTile({
    super.key,
    required this.node,
    required this.child,
  });

  final ThreadedTreeNode node;
  final Widget child;

  static const double _leftMargin = 14.0;
  static const double _gutterStep = 18.0;
  static const double _dotRadius = 3.5;

  double get _contentLeftPadding {
    if (node.depth == 0) {
      // 所有顶层根左对齐：有子节点时左侧留出圆点与干线空间，无子节点也保持头像竖直对齐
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
          painter: _ThreadedTreeGutterPainter(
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

class _ThreadedTreeGutterPainter extends CustomPainter {
  const _ThreadedTreeGutterPainter({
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

  double _colX(int col) => leftMargin + col * gutterStep;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final dotPaint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill;

    // 顶层根头像 38px（上边距 14）-> 中心约 33px；子回复小头像 24px（上边距 6）-> 中心约 18px
    final anchorY = depth == 0 ? 33.0 : 18.0;

    if (depth == 0) {
      if (hasChildren) {
        final x = _colX(0);
        canvas.drawCircle(Offset(x, anchorY), dotRadius, dotPaint);
        canvas.drawLine(
          Offset(x, anchorY + dotRadius),
          Offset(x, size.height),
          linePaint,
        );
      }
      return;
    }

    // 1. 绘制更外层祖先的贯穿竖线
    for (var col = 0; col < depth - 1; col++) {
      if (col < ancestorHasMore.length && ancestorHasMore[col]) {
        final x = _colX(col);
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
      }
    }

    // 2. 绘制直接父级干线 + 圆角拐角连接当前子节点
    final parentX = _colX(depth - 1);
    const cornerRadius = 7.0;
    final elbowStartY = (anchorY - cornerRadius).clamp(0.0, anchorY);
    final stubEndX = hasChildren ? _colX(depth) - dotRadius : parentX + 13.0;

    final path = Path()
      ..moveTo(parentX, 0)
      ..lineTo(parentX, elbowStartY)
      ..quadraticBezierTo(parentX, anchorY, parentX + cornerRadius, anchorY)
      ..lineTo(stubEndX, anchorY);
    canvas.drawPath(path, linePaint);

    // 若父级在当前节点之后还有其他兄弟节点，父干线继续垂直向下延伸
    if (!isLastSibling) {
      canvas.drawLine(
        Offset(parentX, elbowStartY),
        Offset(parentX, size.height),
        linePaint,
      );
    }

    // 3. 若当前子节点本身还有下级回复，在其左侧绘制圆点并向下引出新干线
    if (hasChildren) {
      final selfX = _colX(depth);
      canvas.drawCircle(Offset(selfX, anchorY), dotRadius, dotPaint);
      canvas.drawLine(
        Offset(selfX, anchorY + dotRadius),
        Offset(selfX, size.height),
        linePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ThreadedTreeGutterPainter oldDelegate) {
    if (depth != oldDelegate.depth ||
        hasChildren != oldDelegate.hasChildren ||
        isLastSibling != oldDelegate.isLastSibling ||
        lineColor != oldDelegate.lineColor ||
        dotColor != oldDelegate.dotColor ||
        ancestorHasMore.length != oldDelegate.ancestorHasMore.length) {
      return true;
    }
    for (var i = 0; i < ancestorHasMore.length; i++) {
      if (ancestorHasMore[i] != oldDelegate.ancestorHasMore[i]) return true;
    }
    return false;
  }
}
