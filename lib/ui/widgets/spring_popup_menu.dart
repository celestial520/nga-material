import 'package:material_ui/material_ui.dart';

import '../../core/page_transitions.dart';

/// Q 弹悬浮菜单项数据模型。
class SpringPopupMenuItem<T> {
  const SpringPopupMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.destructive = false,
    this.trailingText,
  });

  final T value;
  final String label;
  final IconData? icon;
  final bool destructive;

  /// 右侧计数 / 辅助文字（例如「关注此人 12」）。
  final String? trailingText;
}

/// 从指定锚点 Q 弹展开悬浮菜单。
Future<T?> showSpringMenu<T>({
  required BuildContext context,
  required Rect? anchorRect,
  required List<SpringPopupMenuItem<T>> items,
}) {
  if (items.isEmpty) return Future<T?>.value(null);
  return Navigator.of(context, rootNavigator: false).push<T>(
    _SpringPopupMenuRoute<T>(anchorRect: anchorRect, items: items),
  );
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
    final selected = await showSpringMenu<T>(
      context: context,
      anchorRect: captureWidgetRect(context),
      items: items,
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

  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 150);

  @override
  bool get barrierDismissible => true;

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.08);

  @override
  String? get barrierLabel => '关闭菜单';

  _MenuLayout _computeLayout(BuildContext context) {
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
    final verticalOffset = openBelow
        ? anchor.bottom + 4.0
        : screen.height - anchor.top + 4.0;

    return _MenuLayout(
      anchorAlignment: anchorAlignment,
      openBelow: openBelow,
      alignRight: alignRight,
      horizontalInset: horizontalInset,
      verticalOffset: verticalOffset,
      maxMenuHeight: maxMenuHeight,
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final layout = _computeLayout(context);
    // 菜单卡片与滚动容器仅构建一次并放入 RepaintBoundary，避免动画中每帧重建并裁掉过冲缩放。
    return RepaintBoundary(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: layout.maxMenuHeight),
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: _buildMenuCard(context, minWidth: 168, maxWidth: 236),
        ),
      ),
    );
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
                          if (item.trailingText != null &&
                              item.trailingText!.isNotEmpty) ...[
                            const SizedBox(width: 14),
                            Text(
                              item.trailingText!,
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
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
    final layout = _computeLayout(context);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, builtChild) {
        final raw = animation.value;
        final isReverse = animation.status == AnimationStatus.reverse;
        final double t;
        final double scale;
        final double opacity;
        if (isReverse) {
          t = Curves.easeOutCubic.transform(raw);
          scale = (0.86 + 0.14 * t).clamp(0.84, 1.0);
          opacity = t.clamp(0.0, 1.0);
        } else {
          t = kPopupMenuSpring.transform(raw);
          scale = (0.72 + 0.28 * t).clamp(0.68, 1.10);
          opacity = (raw / 0.30).clamp(0.0, 1.0);
        }

        final menu = Transform.scale(
          scale: scale,
          alignment: layout.anchorAlignment,
          child: FadeTransition(
            opacity: AlwaysStoppedAnimation<double>(opacity),
            child: builtChild!,
          ),
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            if (layout.openBelow)
              Positioned(
                top: layout.verticalOffset,
                right: layout.alignRight ? layout.horizontalInset : null,
                left: layout.alignRight ? null : layout.horizontalInset,
                child: menu,
              )
            else
              Positioned(
                bottom: layout.verticalOffset,
                right: layout.alignRight ? layout.horizontalInset : null,
                left: layout.alignRight ? null : layout.horizontalInset,
                child: menu,
              ),
          ],
        );
      },
    );
  }
}

class _MenuLayout {
  const _MenuLayout({
    required this.anchorAlignment,
    required this.openBelow,
    required this.alignRight,
    required this.horizontalInset,
    required this.verticalOffset,
    required this.maxMenuHeight,
  });

  final Alignment anchorAlignment;
  final bool openBelow;
  final bool alignRight;
  final double horizontalInset;
  final double verticalOffset;
  final double maxMenuHeight;
}
