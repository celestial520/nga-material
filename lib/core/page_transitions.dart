import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:material_ui/material_ui.dart';


/// 基于 [SpringSimulation] 的真实物理弹簧曲线。
class PhysicsSpringCurve extends Curve {
  PhysicsSpringCurve({
    double mass = 1.0,
    double stiffness = 320.0,
    double damping = 22.0,
    this.durationSeconds = 0.46,
  }) : mass = mass,
       stiffness = stiffness,
       damping = damping,
       _sim = SpringSimulation(
         SpringDescription(
           mass: mass,
           stiffness: stiffness,
           damping: damping,
         ),
         0.0,
         1.0,
         0.0,
       );

  final double mass;
  final double stiffness;
  final double damping;
  final double durationSeconds;
  final SpringSimulation _sim;

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    return _sim.x(t * durationSeconds);
  }
}

/// 流畅顺滑、极轻微有机落位，用于「从哪来，回哪去」容器展开与收回。
final Curve kFluidContainerSpring = PhysicsSpringCurve(
  mass: 1.0,
  stiffness: 260.0,
  damping: 24.5,
  durationSeconds: 0.48,
);

/// 优雅 Q 弹，用于设置 / 关于 / 个人页等选项页。
final Curve kOptionPageSpring = PhysicsSpringCurve(
  mass: 1.0,
  stiffness: 300.0,
  damping: 22.0,
  durationSeconds: 0.44,
);

/// 清脆明显的 iOS Q 弹回弹，用于三个点与头像悬浮菜单。
final Curve kPopupMenuSpring = PhysicsSpringCurve(
  mass: 1.0,
  stiffness: 380.0,
  damping: 19.5,
  durationSeconds: 0.40,
);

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
/// 支持左边缘跟手右滑缩小回弹（小红书式交互）。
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

  /// 流畅流体减速曲线（保留兼容）。
  static const Curve fluidCurve = Cubic(0.20, 0.96, 0.22, 1.0);

  bool _dragging = false;
  Offset _dragOffset = Offset.zero;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 480);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 440);

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  void _onDragStart(DragStartDetails details) {
    if (controller == null || animation?.status == AnimationStatus.reverse) {
      return;
    }
    _dragging = true;
    _dragOffset = Offset.zero;
    navigator?.didStartUserGesture();
  }

  void _onDragUpdate(DragUpdateDetails details, Size screen) {
    if (!_dragging || controller == null) return;
    _dragOffset = Offset(
      (_dragOffset.dx + details.delta.dx).clamp(0.0, screen.width),
      (_dragOffset.dy + details.delta.dy).clamp(
        -screen.height * 0.25,
        screen.height * 0.35,
      ),
    );
    final progress = (1.0 - (_dragOffset.dx / (screen.width * 0.95))).clamp(
      0.28,
      1.0,
    );
    controller!.value = progress;
  }

  void _onDragEnd(DragEndDetails details, Size screen) {
    if (!_dragging || controller == null) return;
    _dragging = false;
    final velocity = details.primaryVelocity ?? 0.0;
    final shouldPop =
        _dragOffset.dx > screen.width * 0.24 || velocity > 520.0;
    _dragOffset = Offset.zero;
    navigator?.didStopUserGesture();
    if (shouldPop) {
      navigator?.pop();
    } else {
      controller!.animateTo(
        1.0,
        duration: const Duration(milliseconds: 360),
        curve: kOptionPageSpring,
      );
    }
  }

  void _onDragCancel() {
    if (!_dragging || controller == null) return;
    _dragging = false;
    _dragOffset = Offset.zero;
    navigator?.didStopUserGesture();
    controller!.animateTo(
      1.0,
      duration: const Duration(milliseconds: 320),
      curve: kOptionPageSpring,
    );
  }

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
        final screen = MediaQuery.sizeOf(context);
        final rawP = animation.value;
        final dragging = _dragging;
        final double p;
        if (dragging) {
          p = rawP;
        } else if (animation.status == AnimationStatus.reverse) {
          p = (1.0 - kFluidContainerSpring.transform(1.0 - rawP)).clamp(
            0.0,
            1.0,
          );
        } else {
          p = kFluidContainerSpring.transform(rawP).clamp(0.0, 1.0);
        }
        final rawS = secondaryAnimation.value;
        final s = (secondaryAnimation.status == AnimationStatus.reverse
                ? kFluidContainerSpring.flipped.transform(rawS)
                : kFluidContainerSpring.transform(rawS))
            .clamp(0.0, 1.0);

        // 静止态：零 Clip / Transform / Shadow，仅挂 28dp 左边缘跟手手势条。
        if (!dragging && rawP >= 0.999 && rawS <= 0.001) {
          return Stack(
            fit: StackFit.expand,
            children: [
              builtChild!,
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 28,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: _onDragStart,
                  onHorizontalDragUpdate: (d) => _onDragUpdate(d, screen),
                  onHorizontalDragEnd: (d) => _onDragEnd(d, screen),
                  onHorizontalDragCancel: _onDragCancel,
                ),
              ),
            ],
          );
        }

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

        var effectiveClip = m.clipRect;
        var effectiveOffset = m.contentOffset;
        var effectiveRadius = m.borderRadius;
        if (dragging) {
          final dragShift = Offset(
            _dragOffset.dx * 0.42,
            _dragOffset.dy * 0.45,
          );
          effectiveClip = m.clipRect.shift(dragShift);
          effectiveOffset = m.contentOffset + dragShift;
          effectiveRadius = (24.0 * (1.0 - p * 0.5)).clamp(12.0, 26.0);
        }

        Widget page = builtChild!;
        if (!dragging && rawP < 0.22) {
          page = FadeTransition(
            opacity: AlwaysStoppedAnimation<double>(
              (rawP / 0.22).clamp(0.0, 1.0),
            ),
            child: page,
          );
        }
        page = Transform.translate(
          offset: effectiveOffset,
          child: Transform.scale(
            scale: m.contentScale,
            alignment: Alignment.topLeft,
            child: page,
          ),
        );
        page = ClipRRect(
          clipper: _RRectClipper(rect: effectiveClip, radius: effectiveRadius),
          child: page,
        );

        Widget current = Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(
                    alpha: (0.22 * p).clamp(0.0, 1.0),
                  ),
                ),
              ),
            ),
            page,
            Positioned.fromRect(
              rect: effectiveClip,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(effectiveRadius),
                    border: Border.all(
                      color: Colors.black.withValues(
                        alpha: (0.10 * p).clamp(0.0, 1.0),
                      ),
                      width: 1,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );

        // 当前页正在被上方新页面覆盖：轻柔暗幕 + 轻微缩放。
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
            scale: 1.0 - 0.035 * s,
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

/// Q 弹选项 / 二级页路由：真物理弹簧过冲缩放 + 下方轻柔上浮。
class SpringOptionPageRoute<T> extends PageRoute<T> {
  SpringOptionPageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  /// Q 弹轻过冲弹簧曲线（保留兼容）。
  static const Curve springCurve = Cubic(0.22, 1.07, 0.36, 1.0);

  @override
  Duration get transitionDuration => const Duration(milliseconds: 440);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 320);

  @override
  bool get opaque => false;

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
        final rawP = animation.value;
        if (rawP >= 0.999 && secondaryAnimation.value <= 0.001) {
          return builtChild!;
        }
        final isReverse = animation.status == AnimationStatus.reverse;
        final t = isReverse
            ? Curves.easeOutCubic.flipped.transform(rawP)
            : kOptionPageSpring.transform(rawP);
        final scale = (0.92 + 0.08 * t).clamp(0.88, 1.05);

        Widget page = builtChild!;
        if (rawP < 0.30) {
          page = FadeTransition(
            opacity: AlwaysStoppedAnimation<double>(
              (rawP / 0.30).clamp(0.0, 1.0),
            ),
            child: page,
          );
        }
        page = FractionalTranslation(
          translation: Offset(0.0, (1.0 - t) * 0.045),
          child: page,
        );
        page = Transform.scale(
          scale: scale,
          alignment: Alignment.center,
          child: page,
        );
        return page;
      },
    );
  }
}
