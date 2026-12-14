import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// 视差景深转场每一帧的纯数值快照，便于精确单测校验。
class ParallaxTransitionMetrics {
  const ParallaxTransitionMetrics({
    required this.primaryOffsetX,
    required this.primaryShadowAlpha,
    required this.secondaryOffsetX,
    required this.secondaryScale,
    required this.secondaryRadius,
    required this.secondaryScrimAlpha,
  });

  /// 入场页水平位移比例（1.0 -> 0.0）。
  final double primaryOffsetX;

  /// 入场页左边缘投影透明度（过渡中最高 0.16，静止态 0.0）。
  final double primaryShadowAlpha;

  /// 底层旧页水平视差位移比例（0.0 -> -0.24）。
  final double secondaryOffsetX;

  /// 底层旧页景深微缩比例（1.0 -> 0.95）。
  final double secondaryScale;

  /// 底层旧页圆角（0.0 -> 20.0）。
  final double secondaryRadius;

  /// 底层旧页淡暗幕透明度（0.0 -> 0.18）。
  final double secondaryScrimAlpha;
}

/// 根据入场 / 底层进度计算一帧的视差景深参数（纯函数）。
ParallaxTransitionMetrics computeParallaxMetrics({
  required double primaryT,
  required double secondaryT,
}) {
  final p = primaryT.clamp(0.0, 1.0);
  final s = secondaryT.clamp(0.0, 1.0);
  final isPrimaryAnimating = p > 0.001 && p < 0.999;
  return ParallaxTransitionMetrics(
    primaryOffsetX: 1.0 - p,
    primaryShadowAlpha: isPrimaryAnimating ? (0.16 * p) : 0.0,
    secondaryOffsetX: -0.24 * s,
    secondaryScale: 1.0 - 0.05 * s,
    secondaryRadius: 20.0 * s,
    secondaryScrimAlpha: 0.18 * s,
  );
}

/// 旗舰视差景深推入转场：入场页全幅滑入 + 柔光左投影，
/// 底层旧页左移视差 + 微缩 + 圆角 + 淡暗幕。
///
/// 静止态（primaryT == 1 且 secondaryT == 0）不构建任何
/// ClipRRect / 阴影 / 暗幕层，保证列表与详情页滑动零额外开销。
class ParallaxDepthPageTransitionsBuilder extends PageTransitionsBuilder {
  const ParallaxDepthPageTransitionsBuilder();

  /// 旗舰级丝滑减速曲线。
  static const Curve enterCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  double _curveT(Animation<double> animation) {
    return animation.status == AnimationStatus.reverse
        ? enterCurve.flipped.transform(animation.value)
        : enterCurve.transform(animation.value);
  }

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // 直接监听原始动画并对 value 做曲线 transform，
    // 避免为每条动画新建 CurvedAnimation（零对象分配、零 dispose 隐患）。
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (context, builtChild) {
        final primaryT = _curveT(animation);
        final secondaryT = _curveT(secondaryAnimation);
        final m = computeParallaxMetrics(
          primaryT: primaryT,
          secondaryT: secondaryT,
        );
        Widget current = builtChild!;

        // 底层旧页景深效果：仅过渡中生效，静止态（s == 0）完全跳过。
        if (secondaryT > 0.001) {
          current = Stack(
            fit: StackFit.passthrough,
            children: [
              current,
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(
                      alpha: m.secondaryScrimAlpha,
                    ),
                  ),
                ),
              ),
            ],
          );
          current = ClipRRect(
            borderRadius: BorderRadius.circular(m.secondaryRadius),
            child: current,
          );
          current = Transform.scale(
            scale: m.secondaryScale,
            alignment: Alignment.center,
            child: current,
          );
          current = FractionalTranslation(
            translation: Offset(m.secondaryOffsetX, 0.0),
            child: current,
          );
        }

        // 入场页全幅滑入 + 柔光左投影：静止态（p == 1）直接返回。
        if (primaryT < 0.999) {
          if (m.primaryShadowAlpha > 0.0) {
            current = DecoratedBox(
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: m.primaryShadowAlpha,
                    ),
                    blurRadius: 28,
                    spreadRadius: -4,
                    offset: const Offset(-6, 0),
                  ),
                ],
              ),
              child: current,
            );
          }
          current = FractionalTranslation(
            translation: Offset(m.primaryOffsetX, 0.0),
            child: current,
          );
        }

        return current;
      },
    );
  }
}

/// 捕获 [context] 对应渲染对象在屏幕坐标系下的矩形，不可用时返回 null。
Rect? captureWidgetRect(BuildContext? context) {
  if (context == null) return null;
  final renderObject = context.findRenderObject();
  if (renderObject is! RenderBox ||
      !renderObject.hasSize ||
      !renderObject.attached) {
    return null;
  }
  final topLeft = renderObject.localToGlobal(Offset.zero);
  if (!topLeft.dx.isFinite || !topLeft.dy.isFinite) return null;
  final size = renderObject.size;
  if (size.width <= 0 || size.height <= 0) return null;
  return topLeft & size;
}

/// 「从哪来，回哪去」容器展开每一帧的纯数值快照。
class SourceContainerMetrics {
  const SourceContainerMetrics({
    required this.clipRect,
    required this.borderRadius,
    required this.contentScale,
    required this.contentOffset,
    required this.scrimAlpha,
    required this.shadowAlpha,
    required this.contentOpacity,
  });

  /// 当前裁剪矩形（由来源卡片矩形过渡到整屏）。
  final Rect clipRect;

  /// 当前圆角（由来源卡片圆角收敛到 0）。
  final double borderRadius;

  /// 页面内容等比缩放（避免文字被拉扁）。
  final double contentScale;

  /// 页面内容位移（由来源卡片左上角回到屏幕原点）。
  final Offset contentOffset;

  /// 底层暗幕透明度（0.0 -> 0.26）。
  final double scrimAlpha;

  /// 容器投影透明度（仅动画中生效，静止态 0.0）。
  final double shadowAlpha;

  /// 页面内容透明度（前 28% 进度内淡入）。
  final double contentOpacity;
}

/// 根据展开进度计算容器展开参数（纯函数）。
SourceContainerMetrics computeSourceContainerMetrics({
  required double t,
  required Rect origin,
  required Size screen,
  double sourceBorderRadius = 16.0,
}) {
  final clamped = t.clamp(0.0, 1.0);
  final fullRect = Offset.zero & screen;
  final clipRect = Rect.lerp(origin, fullRect, clamped) ?? fullRect;
  final borderRadius =
      lerpDouble(sourceBorderRadius, 0.0, clamped) ?? 0.0;
  final startScale = screen.width > 0
      ? (origin.width / screen.width).clamp(0.42, 0.92)
      : 0.85;
  final contentScale = lerpDouble(startScale, 1.0, clamped) ?? 1.0;
  final contentOffset = Offset(
    lerpDouble(origin.left, 0.0, clamped) ?? 0.0,
    lerpDouble(origin.top, 0.0, clamped) ?? 0.0,
  );
  final scrimAlpha = (0.26 * clamped).clamp(0.0, 1.0);
  final isAnimating = clamped > 0.001 && clamped < 0.999;
  final shadowAlpha = isAnimating ? (0.20 * clamped).clamp(0.0, 1.0) : 0.0;
  final contentOpacity = (clamped / 0.28).clamp(0.0, 1.0);
  return SourceContainerMetrics(
    clipRect: clipRect,
    borderRadius: borderRadius,
    contentScale: contentScale,
    contentOffset: contentOffset,
    scrimAlpha: scrimAlpha,
    shadowAlpha: shadowAlpha,
    contentOpacity: contentOpacity,
  );
}

class _RRectClipper extends CustomClipper<RRect> {
  const _RRectClipper({required this.rect, required this.radius});

  final Rect rect;
  final double radius;

  @override
  RRect getClip(Size size) =>
      RRect.fromRectAndRadius(rect, Radius.circular(radius));

  @override
  bool shouldReclip(covariant _RRectClipper old) =>
      old.rect != rect || old.radius != radius;
}

/// 「从哪来，回哪去」容器展开路由：
/// 从来源卡片矩形展开为全屏页面，返回时再收回来源卡片。
class SourceContainerPageRoute<T> extends PageRoute<T> {
  SourceContainerPageRoute({
    required this.builder,
    this.sourceRect,
    this.sourceBorderRadius = 16.0,
    super.settings,
  });

  final WidgetBuilder builder;
  final Rect? sourceRect;
  final double sourceBorderRadius;

  /// 流畅流体减速曲线。
  static const Curve fluidCurve = Cubic(0.20, 0.96, 0.22, 1.0);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 460);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 420);

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return RepaintBoundary(child: builder(context));
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (context, builtChild) {
        final rawP = animation.value;
        final p = animation.status == AnimationStatus.reverse
            ? fluidCurve.flipped.transform(rawP)
            : fluidCurve.transform(rawP);
        final rawS = secondaryAnimation.value;
        final s = secondaryAnimation.status == AnimationStatus.reverse
            ? fluidCurve.flipped.transform(rawS)
            : fluidCurve.transform(rawS);

        // 静止态优化：零 Clip / Transform / Shadow 开销。
        if (p >= 0.999 && s <= 0.001) {
          return builtChild!;
        }

        final screen = MediaQuery.sizeOf(context);
        Rect origin;
        final src = sourceRect;
        if (src != null) {
          final left = src.left.clamp(0.0, screen.width).toDouble();
          final top = src.top.clamp(0.0, screen.height).toDouble();
          final right = src.right.clamp(left, screen.width).toDouble();
          final bottom = src.bottom.clamp(top, screen.height).toDouble();
          final adjusted = Rect.fromLTRB(left, top, right, bottom);
          if (adjusted.width > 1.0 && adjusted.height > 1.0) {
            origin = adjusted;
          } else {
            origin = Rect.fromCenter(
              center: Offset(screen.width / 2, screen.height * 0.52),
              width: screen.width * 0.88,
              height: 112,
            );
          }
        } else {
          origin = Rect.fromCenter(
            center: Offset(screen.width / 2, screen.height * 0.52),
            width: screen.width * 0.88,
            height: 112,
          );
        }

        final m = computeSourceContainerMetrics(
          t: p,
          origin: origin,
          screen: screen,
          sourceBorderRadius: sourceBorderRadius,
        );

        Widget current;
        if (p < 0.999) {
          Widget page = Opacity(
            opacity: m.contentOpacity.clamp(0.0, 1.0),
            child: builtChild!,
          );
          page = Transform.translate(
            offset: m.contentOffset,
            child: Transform.scale(
              scale: m.contentScale,
              alignment: Alignment.topLeft,
              child: page,
            ),
          );
          page = ClipRRect(
            clipper: _RRectClipper(
              rect: m.clipRect,
              radius: m.borderRadius,
            ),
            child: page,
          );
          current = Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(
                      alpha: m.scrimAlpha.clamp(0.0, 1.0),
                    ),
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: m.clipRect,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(m.borderRadius),
                      boxShadow: m.shadowAlpha > 0
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: m.shadowAlpha.clamp(0.0, 1.0),
                                ),
                                blurRadius: 28,
                                spreadRadius: -2,
                                offset: const Offset(0, 10),
                              ),
                            ]
                          : const [],
                    ),
                  ),
                ),
              ),
              page,
            ],
          );
        } else {
          current = builtChild!;
        }

        // 当前页正在被上方新页面覆盖：柔和景深退让。
        if (s > 0.001) {
          final m2 = computeParallaxMetrics(primaryT: 1.0, secondaryT: s);
          Widget wrapped = Stack(
            fit: StackFit.passthrough,
            children: [
              current,
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(
                      alpha: m2.secondaryScrimAlpha.clamp(0.0, 1.0),
                    ),
                  ),
                ),
              ),
            ],
          );
          wrapped = ClipRRect(
            borderRadius: BorderRadius.circular(m2.secondaryRadius),
            child: wrapped,
          );
          wrapped = Transform.scale(
            scale: 1.0 - 0.04 * s.clamp(0.0, 1.0),
            alignment: Alignment.center,
            child: wrapped,
          );
          current = wrapped;
        }

        return current;
      },
    );
  }
}

/// Q 弹选项 / 二级页路由：轻微过冲缩放 + 下方轻柔上浮。
class SpringOptionPageRoute<T> extends PageRoute<T> {
  SpringOptionPageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  /// Q 弹轻过冲弹簧曲线。
  static const Curve springCurve = Cubic(0.22, 1.07, 0.36, 1.0);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 420);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 340);

  @override
  bool get opaque => true;

  @override
  bool get maintainState => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return RepaintBoundary(child: builder(context));
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (context, builtChild) {
        final raw = animation.value;
        if (raw >= 0.999 && secondaryAnimation.value <= 0.001) {
          return builtChild!;
        }
        final isReverse = animation.status == AnimationStatus.reverse;
        final t = isReverse
            ? Curves.easeInCubic.transform(raw)
            : springCurve.transform(raw);
        final scale = (0.93 + 0.07 * t).clamp(0.85, 1.1);
        final offsetY = (1.0 - t) * 0.05;
        final opacity = (raw / 0.35).clamp(0.0, 1.0);
        final scrimAlpha = (0.16 * raw).clamp(0.0, 1.0);

        Widget page = Opacity(opacity: opacity, child: builtChild!);
        page = FractionalTranslation(
          translation: Offset(0.0, offsetY),
          child: page,
        );
        page = Transform.scale(
          scale: scale,
          alignment: Alignment.center,
          child: page,
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: scrimAlpha),
                ),
              ),
            ),
            page,
          ],
        );
      },
    );
  }
}
