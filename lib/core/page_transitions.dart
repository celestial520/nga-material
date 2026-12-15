import 'dart:async' show Completer;
import 'dart:ui' as ui show Gradient, lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:flutter/rendering.dart' show RenderProxyBox;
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
         SpringDescription(mass: mass, stiffness: stiffness, damping: damping),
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

/// 流畅顺滑、极轻微有机落位（保留导出以兼容既有引用）。
final Curve kFluidContainerSpring = PhysicsSpringCurve(
  mass: 1.0,
  stiffness: 260.0,
  damping: 24.5,
  durationSeconds: 0.48,
);

/// 优雅 Q 弹（保留导出以兼容既有引用）。
final Curve kOptionPageSpring = PhysicsSpringCurve(
  mass: 1.0,
  stiffness: 300.0,
  damping: 22.0,
  durationSeconds: 0.44,
);

/// 清脆干脆的悬浮菜单弹簧曲线，无长拖尾。
final Curve kPopupMenuSpring = PhysicsSpringCurve(
  mass: 1.0,
  stiffness: 420.0,
  damping: 24.0,
  durationSeconds: 0.28,
);

/// 等待路由入场 / 退场转场动画结束，避免页面刚滑入一半时触发大树重建掉帧。
Future<void> waitForRouteTransition(Animation<double>? animation) {
  if (animation == null ||
      animation is AlwaysStoppedAnimation ||
      animation.status == AnimationStatus.completed ||
      animation.status == AnimationStatus.dismissed ||
      (animation.status == AnimationStatus.forward &&
          animation.value >= 1.0) ||
      (animation.status == AnimationStatus.reverse &&
          animation.value <= 0.0)) {
    return Future<void>.value();
  }
  final completer = Completer<void>();
  void listener(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      animation.removeStatusListener(listener);
      if (!completer.isCompleted) completer.complete();
    }
  }

  animation.addStatusListener(listener);
  return completer.future;
}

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

class _ParallaxOverlay extends SingleChildRenderObjectWidget {
  const _ParallaxOverlay({
    required this.scrimAlpha,
    required this.leftShadowAlpha,
    required super.child,
  });

  final double scrimAlpha;
  final double leftShadowAlpha;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderParallaxOverlay(
      scrimAlpha: scrimAlpha,
      leftShadowAlpha: leftShadowAlpha,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderParallaxOverlay renderObject,
  ) {
    renderObject
      ..scrimAlpha = scrimAlpha
      ..leftShadowAlpha = leftShadowAlpha;
  }
}

class _RenderParallaxOverlay extends RenderProxyBox {
  _RenderParallaxOverlay({
    required double scrimAlpha,
    required double leftShadowAlpha,
  }) {
    _scrimAlpha = scrimAlpha;
    _leftShadowAlpha = leftShadowAlpha;
  }

  late double _scrimAlpha;
  double get scrimAlpha => _scrimAlpha;
  set scrimAlpha(double value) {
    if (_scrimAlpha == value) return;
    _scrimAlpha = value;
    markNeedsPaint();
  }

  late double _leftShadowAlpha;
  double get leftShadowAlpha => _leftShadowAlpha;
  set leftShadowAlpha(double value) {
    if (_leftShadowAlpha == value) return;
    _leftShadowAlpha = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child != null) {
      context.paintChild(child!, offset);
    }
    if (_scrimAlpha > 0.001) {
      context.canvas.drawRect(
        offset & size,
        Paint()..color = Colors.black.withValues(alpha: _scrimAlpha.clamp(0.0, 1.0)),
      );
    }
    if (_leftShadowAlpha > 0.001) {
      final rect = Rect.fromLTWH(offset.dx - 16.0, offset.dy, 16.0, size.height);
      final paint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(rect.left, rect.top),
          Offset(rect.right, rect.top),
          [
            const Color(0x00000000),
            Colors.black.withValues(alpha: _leftShadowAlpha.clamp(0.0, 1.0)),
          ],
        );
      context.canvas.drawRect(rect, paint);
    }
  }
}

/// 旗舰视差景深推入转场：入场页全幅滑入 + 零模糊渐变左边缘阴影，
/// 底层旧页左移视差 + 景深微缩 + 淡暗幕。
///
/// 全程保持树结构 100% 恒定，不因动画进度跨越阈值而重建子页面；
/// 零高斯模糊 `BoxShadow`、零全屏 `ClipRRect`、零 `saveLayer`。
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
    // 路由外层只包裹一次 RepaintBoundary，滑入与退场直接复用 GPU 纹理缓存。
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: RepaintBoundary(child: child),
      builder: (context, builtChild) {
        final primaryT = _curveT(animation);
        final secondaryT = _curveT(secondaryAnimation);
        final m = computeParallaxMetrics(
          primaryT: primaryT,
          secondaryT: secondaryT,
        );
        return FractionalTranslation(
          translation: Offset(m.primaryOffsetX + m.secondaryOffsetX, 0.0),
          child: Transform.scale(
            scale: m.secondaryScale,
            alignment: Alignment.center,
            child: _ParallaxOverlay(
              scrimAlpha: m.secondaryScrimAlpha,
              leftShadowAlpha: m.primaryShadowAlpha,
              child: builtChild!,
            ),
          ),
        );
      },
    );
  }
}

/// 全站统一的轻量不透明旗舰视差路由。
class ParallaxPageRoute<T> extends PageRoute<T> {
  ParallaxPageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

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
    return builder(context);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (Theme.of(context).platform == TargetPlatform.iOS) {
      return const CupertinoPageTransitionsBuilder().buildTransitions<T>(
        this,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    return const ParallaxDepthPageTransitionsBuilder().buildTransitions<T>(
      this,
      context,
      animation,
      secondaryAnimation,
      child,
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

/// 容器展开指标快照（纯函数模型，保留兼容性与单测）。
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

  final Rect clipRect;
  final double borderRadius;
  final double contentScale;
  final Offset contentOffset;
  final double scrimAlpha;
  final double shadowAlpha;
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
      ui.lerpDouble(sourceBorderRadius, 0.0, clamped) ?? 0.0;
  final startScale = screen.width > 0
      ? (origin.width / screen.width).clamp(0.42, 0.92)
      : 0.85;
  final contentScale = ui.lerpDouble(startScale, 1.0, clamped) ?? 1.0;
  final contentOffset = Offset(
    ui.lerpDouble(origin.left, 0.0, clamped) ?? 0.0,
    ui.lerpDouble(origin.top, 0.0, clamped) ?? 0.0,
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

/// 统一切换为轻量不透明旗舰视差转场（保留类名与构造参数以兼容现有调用方）。
class SourceContainerPageRoute<T> extends ParallaxPageRoute<T> {
  SourceContainerPageRoute({
    required super.builder,
    this.sourceRect,
    this.sourceBorderRadius = 16.0,
    super.settings,
  });

  final Rect? sourceRect;
  final double sourceBorderRadius;

  /// 流畅流体减速曲线（保留兼容）。
  static const Curve fluidCurve = Cubic(0.20, 0.96, 0.22, 1.0);
}

/// 选项 / 二级页统一使用轻量不透明旗舰视差转场（保留类名以兼容现有调用方）。
class SpringOptionPageRoute<T> extends ParallaxPageRoute<T> {
  SpringOptionPageRoute({required super.builder, super.settings});

  /// Q 弹轻过冲弹簧曲线（保留兼容）。
  static const Curve springCurve = Cubic(0.22, 1.07, 0.36, 1.0);
}
