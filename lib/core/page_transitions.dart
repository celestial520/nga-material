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
