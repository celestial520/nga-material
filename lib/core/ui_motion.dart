import 'package:material_ui/material_ui.dart';

/// 按压缩放样式档位，借鉴 Melodia `Motion.kt` 的克制分级规范。
@immutable
class PressStyle {
  const PressStyle({required this.scale});

  /// 按下时的缩放比例（0..1，1.0 表示不缩放）。
  final double scale;
}

/// 按组件类型划分的全局按压缩放档位。
abstract final class AppPress {
  /// 版块/内容卡片
  static const card = PressStyle(scale: 0.96);

  /// 药丸/弹窗操作按钮
  static const pill = PressStyle(scale: 0.94);

  /// 图标按钮
  static const icon = PressStyle(scale: 0.88);

  /// 主行动按钮（如悬浮回帖/发帖按钮）
  static const action = PressStyle(scale: 0.97);

  /// 满屏宽帖子列表行：压缩幅度小，避免两侧露出过多留白
  static const row = PressStyle(scale: 0.99);

  /// 底栏 Tab
  static const tab = PressStyle(scale: 0.90);

  /// 无缩放
  static const none = PressStyle(scale: 1.0);
}

/// 全应用统一动效时长与曲线参数（借鉴 Melodia `Motion.kt` / `UiMotion.kt`）。
abstract final class AppMotion {
  /// 按下跟手：90ms 线性无拖沓
  static const Duration pressDownDuration = Duration(milliseconds: 90);
  static const Curve pressDownCurve = Curves.linear;

  /// 抬起收尾：130ms FastOutSlowIn，不乱加回弹
  static const Duration pressUpDuration = Duration(milliseconds: 130);
  static const Curve pressUpCurve = Curves.fastOutSlowIn;

  /// BottomSheet 顺滑弹出与收起
  static const Duration sheetEnterDuration = Duration(milliseconds: 280);
  static const Duration sheetExitDuration = Duration(milliseconds: 210);

  /// 顶栏/底部胶囊显隐时长
  static const Duration panelRevealDuration = Duration(milliseconds: 240);

  /// 无过冲克制物理弹簧（对应 Melodia `DampingRatioNoBouncy`）
  static final SpringDescription noBounceSpring =
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: 300.0,
        ratio: 1.0,
      );

  /// 统一的 BottomSheet 动画样式
  static final AnimationStyle sheetAnimationStyle = AnimationStyle(
    duration: sheetEnterDuration,
    reverseDuration: sheetExitDuration,
    curve: Curves.fastOutSlowIn,
    reverseCurve: Curves.easeInCubic,
  );
}

/// 纯合成层按压缩放容器：
/// - 使用 [Listener] 监听原始指针事件，不与 [InkWell]、长按或列表滚动竞争手势；
/// - 手指滑动超过 8px 时自动复位，避免滚动列表时条目卡在缩放态；
/// - 始终保持 [Transform] 层级稳定并通过 [AnimatedBuilder] 缓存 `child`，
///   按压/抬起过程 0 次子组件重建、0 次重排、且不会打断内部 [InkWell] 手势。
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.style = AppPress.card,
    this.enabled = true,
  });

  final Widget child;
  final PressStyle style;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  static const double _moveCancelSlop = 8.0;

  /// 仅在首次按压时懒加载 Ticker/Controller，避免长列表中几十个静止卡片浪费资源。
  AnimationController? _ctrl;

  int? _activePointer;
  Offset? _downPosition;
  bool _pressed = false;
  bool _disposed = false;

  AnimationController _ensureController() {
    final existing = _ctrl;
    if (existing != null) return existing;
    final created = AnimationController(
      vsync: this,
      duration: AppMotion.pressDownDuration,
      reverseDuration: AppMotion.pressUpDuration,
    );
    _ctrl = created;
    if (mounted) {
      setState(() {});
    }
    return created;
  }

  @override
  void didUpdateWidget(covariant PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _release();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _ctrl?.dispose();
    super.dispose();
  }

  void _press(PointerDownEvent event) {
    if (_disposed || !mounted) return;
    if (!widget.enabled || widget.style.scale >= 1.0) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    _activePointer = event.pointer;
    _downPosition = event.position;
    _pressed = true;
    _ensureController().animateTo(
      1.0,
      duration: AppMotion.pressDownDuration,
      curve: AppMotion.pressDownCurve,
    );
  }

  void _onMove(PointerMoveEvent event) {
    if (_disposed || !mounted) return;
    if (!_pressed || event.pointer != _activePointer) return;
    final start = _downPosition;
    if (start != null && (event.position - start).distance > _moveCancelSlop) {
      _release();
    }
  }

  void _release([int? pointer]) {
    if (_disposed || !mounted) return;
    if (pointer != null && _activePointer != pointer) return;
    _activePointer = null;
    _downPosition = null;
    if (!_pressed) return;
    _pressed = false;
    _ctrl?.animateBack(
      0.0,
      duration: AppMotion.pressUpDuration,
      curve: AppMotion.pressUpCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || widget.style.scale >= 1.0) {
      return widget.child;
    }
    final ctrl = _ctrl;
    final Widget scaled = ctrl == null
        ? Transform.scale(
            scale: 1.0,
            alignment: Alignment.center,
            child: widget.child,
          )
        : AnimatedBuilder(
            animation: ctrl,
            child: widget.child,
            builder: (context, child) {
              final scale = 1.0 - (1.0 - widget.style.scale) * ctrl.value;
              return Transform.scale(
                scale: scale,
                alignment: Alignment.center,
                child: child,
              );
            },
          );
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _press,
      onPointerMove: _onMove,
      onPointerUp: (e) => _release(e.pointer),
      onPointerCancel: (e) => _release(e.pointer),
      child: scaled,
    );
  }
}

/// 延迟指定帧数再挂载重型子树（借鉴 Melodia 双帧预热思路），
/// 避免弹窗或转场首帧同时执行重型布局导致掉帧。
class DeferredFrameMount extends StatefulWidget {
  const DeferredFrameMount({
    super.key,
    required this.child,
    this.frames = 2,
    this.placeholder = const SizedBox.shrink(),
  });

  final Widget child;
  final int frames;
  final Widget placeholder;

  @override
  State<DeferredFrameMount> createState() => _DeferredFrameMountState();
}

class _DeferredFrameMountState extends State<DeferredFrameMount> {
  bool _ready = false;
  int _remaining = 0;

  @override
  void initState() {
    super.initState();
    if (widget.frames <= 0) {
      _ready = true;
    } else {
      _remaining = widget.frames;
      _scheduleNextFrame();
    }
  }

  void _scheduleNextFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _remaining -= 1;
      if (_remaining <= 0) {
        setState(() => _ready = true);
      } else {
        _scheduleNextFrame();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return _ready ? widget.child : widget.placeholder;
  }
}
