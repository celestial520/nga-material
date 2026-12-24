import 'dart:async' show Completer, Timer;
import 'dart:ui' as ui show Gradient, Shader, lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        LayerHandle,
        PipelineOwner,
        RenderProxyBox,
        TransformLayer;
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
Future<void> waitForRouteTransition(
  Animation<double>? animation, {
  Duration? maxWait,
}) {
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
  Timer? capTimer;
  void finish() {
    capTimer?.cancel();
    if (!completer.isCompleted) completer.complete();
  }

  void listener(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      animation.removeStatusListener(listener);
      finish();
    }
  }

  animation.addStatusListener(listener);
  if (maxWait != null) {
    capTimer = Timer(maxWait, () {
      animation.removeStatusListener(listener);
      finish();
    });
  }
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

/// 直接在 RenderObject 层监听动画并完成平移、景深微缩、暗幕与缓存边缘阴影绘制，
/// 转场期间 0 次 Widget 重建、0 次子页面重排、0 次 Shader 每帧重复分配，
/// 配合 120Hz 屏幕实现类 iOS 原生推入的丝滑无掉帧手感。
class _ParallaxTransition extends SingleChildRenderObjectWidget {
  const _ParallaxTransition({
    required this.primaryAnimation,
    required this.secondaryAnimation,
    required super.child,
  });

  final Animation<double> primaryAnimation;
  final Animation<double> secondaryAnimation;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderParallaxTransition(
      primaryAnimation: primaryAnimation,
      secondaryAnimation: secondaryAnimation,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderParallaxTransition renderObject,
  ) {
    renderObject
      ..primaryAnimation = primaryAnimation
      ..secondaryAnimation = secondaryAnimation;
  }
}

class _RenderParallaxTransition extends RenderProxyBox {
  _RenderParallaxTransition({
    required this._primaryAnimation,
    required this._secondaryAnimation,
  });

  static const Curve _iosCurve = Cubic(0.28, 0.90, 0.28, 1.0);

  Animation<double> _primaryAnimation;
  Animation<double> _secondaryAnimation;

  static final ui.Shader _edgeShadowShader = ui.Gradient.linear(
    const Offset(-16.0, 0.0),
    Offset.zero,
    const [Color(0x00000000), Color(0xFF000000)],
  );

  final LayerHandle<TransformLayer> _transformLayer =
      LayerHandle<TransformLayer>();
  final Paint _scrimPaint = Paint();
  final Paint _shadowPaint = Paint()..shader = _edgeShadowShader;

  @override
  bool get alwaysNeedsCompositing => true;

  set primaryAnimation(Animation<double> value) {
    if (_primaryAnimation == value) return;
    if (attached) _primaryAnimation.removeListener(_onTick);
    _primaryAnimation = value;
    if (attached) _primaryAnimation.addListener(_onTick);
    markNeedsPaint();
  }

  set secondaryAnimation(Animation<double> value) {
    if (_secondaryAnimation == value) return;
    if (attached) _secondaryAnimation.removeListener(_onTick);
    _secondaryAnimation = value;
    if (attached) _secondaryAnimation.addListener(_onTick);
    markNeedsPaint();
  }

  void _onTick() {
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _primaryAnimation.addListener(_onTick);
    _secondaryAnimation.addListener(_onTick);
  }

  @override
  void detach() {
    _primaryAnimation.removeListener(_onTick);
    _secondaryAnimation.removeListener(_onTick);
    _transformLayer.layer = null;
    super.detach();
  }

  @override
  void dispose() {
    _transformLayer.layer = null;
    super.dispose();
  }

  double _curved(Animation<double> anim) {
    final v = anim.value.clamp(0.0, 1.0);
    if (v <= 0.0) return 0.0;
    if (v >= 1.0) return 1.0;
    return anim.status == AnimationStatus.reverse
        ? _iosCurve.flipped.transform(v)
        : _iosCurve.transform(v);
  }

  Matrix4? _buildTransform(ParallaxTransitionMetrics m) {
    final dx = (m.primaryOffsetX + m.secondaryOffsetX) * size.width;
    final scale = m.secondaryScale;
    final hasOffset = dx.abs() > 0.001;
    final hasScale = (scale - 1.0).abs() > 0.0005;
    if (!hasOffset && !hasScale) return null;

    final matrix = Matrix4.identity();
    if (hasOffset) {
      matrix.translateByDouble(dx, 0.0, 0.0, 1.0);
    }
    if (hasScale) {
      final cx = size.width * 0.5;
      final cy = size.height * 0.5;
      matrix
        ..translateByDouble(cx, cy, 0.0, 1.0)
        ..scaleByDouble(scale, scale, 1.0, 1.0)
        ..translateByDouble(-cx, -cy, 0.0, 1.0);
    }
    return matrix;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final m = computeParallaxMetrics(
      primaryT: _curved(_primaryAnimation),
      secondaryT: _curved(_secondaryAnimation),
    );
    final transform = _buildTransform(m);
    if (transform == null) {
      return super.hitTest(result, position: position);
    }
    return result.addWithPaintTransform(
      transform: transform,
      position: position,
      hitTest: (BoxHitTestResult result, Offset position) {
        return super.hitTest(result, position: position);
      },
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final m = computeParallaxMetrics(
      primaryT: _curved(_primaryAnimation),
      secondaryT: _curved(_secondaryAnimation),
    );
    final transform = _buildTransform(m);

    void paintContent(PaintingContext ctx, Offset off) {
      ctx.paintChild(child!, off);
      if (m.secondaryScrimAlpha > 0.001) {
        _scrimPaint.color = Colors.black.withValues(
          alpha: m.secondaryScrimAlpha.clamp(0.0, 1.0),
        );
        ctx.canvas.drawRect(off & size, _scrimPaint);
      }
      if (m.primaryShadowAlpha > 0.001) {
        final alpha = m.primaryShadowAlpha.clamp(0.0, 1.0);
        _shadowPaint.color = Color.fromARGB((alpha * 255).round(), 0, 0, 0);
        ctx.canvas.save();
        ctx.canvas.translate(off.dx, off.dy);
        ctx.canvas.drawRect(
          Rect.fromLTWH(-16.0, 0.0, 16.0, size.height),
          _shadowPaint,
        );
        ctx.canvas.restore();
      }
    }

    if (transform == null) {
      _transformLayer.layer = null;
      paintContent(context, offset);
      return;
    }

    _transformLayer.layer = context.pushTransform(
      needsCompositing,
      offset,
      transform,
      paintContent,
      oldLayer: _transformLayer.layer,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final m = computeParallaxMetrics(
      primaryT: _curved(_primaryAnimation),
      secondaryT: _curved(_secondaryAnimation),
    );
    final local = _buildTransform(m);
    if (local != null) {
      transform.multiply(local);
    }
  }
}

/// 旗舰视差景深推入转场（类 iOS 丝滑手感）：
/// - 入场页从右向左全幅平滑推入 + 缓存线性渐变左边缘阴影；
/// - 底层旧页向左视差微移 + 轻微景深缩放 + 淡暗幕；
/// - 全程在 RenderObject 合成层驱动，0 次 Widget rebuild、零 `ClipRRect`、零 `saveLayer`。
class ParallaxDepthPageTransitionsBuilder extends PageTransitionsBuilder {
  const ParallaxDepthPageTransitionsBuilder();

  /// 类 iOS 丝滑减速曲线。
  static const Curve enterCurve = Cubic(0.28, 0.90, 0.28, 1.0);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _ParallaxTransition(
      primaryAnimation: animation,
      secondaryAnimation: secondaryAnimation,
      child: RepaintBoundary(child: child),
    );
  }
}

/// 全站统一的轻量不透明类 iOS 视差路由。
class ParallaxPageRoute<T> extends PageRoute<T> {
  ParallaxPageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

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

/// 统一切换为轻量不透明类 iOS 视差转场（保留类名与构造参数以兼容现有调用方）。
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

/// 选项 / 二级页统一使用轻量不透明类 iOS 视差转场（保留类名以兼容现有调用方）。
class SpringOptionPageRoute<T> extends ParallaxPageRoute<T> {
  SpringOptionPageRoute({required super.builder, super.settings});

  /// Q 弹轻过冲弹簧曲线（保留兼容）。
  static const Curve springCurve = Cubic(0.22, 1.07, 0.36, 1.0);
}
