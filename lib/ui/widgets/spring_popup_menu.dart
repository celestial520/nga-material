import 'package:material_ui/material_ui.dart';

import '../../core/page_transitions.dart';

/// Q 弹悬浮菜单项数据模型。
class SpringPopupMenuItem<T> {
  const SpringPopupMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.destructive = false,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool destructive;
}

/// Q 弹「三个点」悬浮菜单按钮：
/// 按钮保持原位，点击时从按钮锚点 Q 弹展开圆角悬浮菜单。
class SpringPopupMenuButton<T> extends StatelessWidget {
  const SpringPopupMenuButton({
    super.key,
    required this.itemBuilder,
    required this.onSelected,
    this.tooltip,
    this.icon,
    this.padding,
  });

  final List<SpringPopupMenuItem<T>> Function(BuildContext context) itemBuilder;
  final ValueChanged<T> onSelected;
  final String? tooltip;
  final Widget? icon;
  final EdgeInsetsGeometry? padding;

  Future<void> _openMenu(BuildContext context) async {
    final items = itemBuilder(context);
    if (items.isEmpty) return;
    final anchor = captureWidgetRect(context);
    final selected = await Navigator.of(context, rootNavigator: false).push<T>(
      _SpringPopupMenuRoute<T>(anchorRect: anchor, items: items),
    );
    if (selected != null) {
      onSelected(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      padding: padding,
      icon: icon ?? const Icon(Icons.more_vert),
      onPressed: () => _openMenu(context),
    );
  }
}

class _SpringPopupMenuRoute<T> extends PopupRoute<T> {
  _SpringPopupMenuRoute({required this.anchorRect, required this.items});

  final Rect? anchorRect;
  final List<SpringPopupMenuItem<T>> items;

  /// 带清晰 iOS 弹性回弹的 Q 弹曲线。
  static const Curve springCurve = Cubic(0.22, 1.18, 0.36, 1.0);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 340);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.08);

  @override
  String? get barrierLabel => '关闭菜单';

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return const SizedBox.shrink();
  }

  Widget _buildMenuCard(
    BuildContext context, {
    required double minWidth,
    required double maxWidth,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: minWidth, maxWidth: maxWidth),
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in items)
                  InkWell(
                    onTap: () => Navigator.of(context).pop(item.value),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (item.icon != null) ...[
                            Icon(
                              item.icon,
                              size: 18,
                              color: item.destructive
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 10),
                          ],
                          Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: item.destructive
                                  ? scheme.error
                                  : scheme.onSurface,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    final padding = media.padding;
    final anchor =
        anchorRect ??
        Rect.fromLTWH(
          screen.width - padding.right - 48,
          padding.top + 4,
          48,
          48,
        );

    final alignRight = anchor.center.dx >= screen.width / 2;
    final leftLimit = padding.left + 12.0;
    final rightLimit = padding.right + 12.0;
    final rawAvailableWidth = screen.width - leftLimit - rightLimit;
    final maxMenuWidth = rawAvailableWidth < 168.0
        ? rawAvailableWidth
        : 228.0;
    final minMenuWidth = rawAvailableWidth < 168.0 ? 0.0 : 168.0;

    final spaceBelow = screen.height - anchor.bottom - padding.bottom;
    final spaceAbove = anchor.top - padding.top;
    final openBelow = spaceBelow >= 260 || spaceBelow >= spaceAbove;
    final anchorAlignment = openBelow
        ? (alignRight ? Alignment.topRight : Alignment.topLeft)
        : (alignRight ? Alignment.bottomRight : Alignment.bottomLeft);

    final double horizontalInset;
    if (alignRight) {
      final maxInset = screen.width - leftLimit - 120.0;
      final lower = rightLimit;
      final upper = maxInset < lower ? lower : maxInset;
      horizontalInset = (screen.width - anchor.right).clamp(lower, upper);
    } else {
      final maxInset = screen.width - rightLimit - 120.0;
      final lower = leftLimit;
      final upper = maxInset < lower ? lower : maxInset;
      horizontalInset = anchor.left.clamp(lower, upper);
    }

    final availableHeight = openBelow ? spaceBelow - 4.0 : spaceAbove - 4.0;
    final maxMenuHeight = availableHeight < 120.0 ? 120.0 : availableHeight;

    final menuCard = _buildMenuCard(
      context,
      minWidth: minMenuWidth,
      maxWidth: maxMenuWidth,
    );

    return AnimatedBuilder(
      animation: animation,
      child: menuCard,
      builder: (context, builtChild) {
        final raw = animation.value;
        final isReverse = animation.status == AnimationStatus.reverse;
        final t = isReverse
            ? Curves.easeInCubic.transform(raw)
            : springCurve.transform(raw);
        final scale = (0.78 + 0.22 * t).clamp(0.7, 1.08);
        final opacity = (raw / 0.4).clamp(0.0, 1.0);
        Widget menu = Opacity(
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            alignment: anchorAlignment,
            child: builtChild,
          ),
        );
        menu = ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxMenuHeight),
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: RepaintBoundary(child: menu),
          ),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            if (openBelow)
              Positioned(
                top: anchor.bottom + 4.0,
                right: alignRight ? horizontalInset : null,
                left: alignRight ? null : horizontalInset,
                child: menu,
              )
            else
              Positioned(
                bottom: screen.height - anchor.top + 4.0,
                right: alignRight ? horizontalInset : null,
                left: alignRight ? null : horizontalInset,
                child: menu,
              ),
          ],
        );
      },
    );
  }
}
