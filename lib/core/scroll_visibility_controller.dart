import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// 控制阅读页 / 列表页悬浮控件与顶部标题栏的下滑隐藏、上滑弹回与停顿自动恢复。
///
/// 使用 [ValueNotifier] 局部驱动动画，滚动过程中不会触发整个页面 `setState`，
/// 保证 120Hz 高刷屏幕下的流畅帧率。
class ScrollVisibilityController {
  ScrollVisibilityController({
    this.hideThreshold = 18.0,
    this.showThreshold = 12.0,
    this.topRevealOffset = 24.0,
    this.idleRevealDelay = const Duration(milliseconds: 1500),
  });

  final double hideThreshold;
  final double showThreshold;
  final double topRevealOffset;
  final Duration idleRevealDelay;

  /// 底部悬浮胶囊 / 悬浮按钮（FAB）是否可见。
  final ValueNotifier<bool> controlsVisible = ValueNotifier<bool>(true);

  /// 顶部标题栏（AppBar）是否可见。
  final ValueNotifier<bool> appBarVisible = ValueNotifier<bool>(true);

  Timer? _idleTimer;
  double _accumulatedDelta = 0.0;
  bool _disposed = false;

  void showAll() {
    if (_disposed) return;
    _cancelIdleTimer();
    _accumulatedDelta = 0.0;
    if (!controlsVisible.value) controlsVisible.value = true;
    if (!appBarVisible.value) appBarVisible.value = true;
  }

  bool handleNotification(ScrollNotification notification) {
    if (_disposed) return false;
    if (notification.depth != 0) return false;
    if (notification.metrics.axis != Axis.vertical) return false;

    final metrics = notification.metrics;

    if (notification is ScrollStartNotification) {
      _cancelIdleTimer();
      return false;
    }

    if (notification is ScrollEndNotification) {
      _accumulatedDelta = 0.0;
      if (metrics.pixels <= metrics.minScrollExtent + 4) {
        showAll();
      } else if (metrics.maxScrollExtent > 0 &&
          metrics.pixels >= metrics.maxScrollExtent - 4) {
        _cancelIdleTimer();
        if (!controlsVisible.value) controlsVisible.value = true;
      } else if (!controlsVisible.value) {
        _scheduleIdleReveal();
      }
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0.0;
      if (delta == 0.0) return false;

      // 拉到顶部附近：全部立刻显示
      if (metrics.pixels <= metrics.minScrollExtent + 4) {
        showAll();
        return false;
      }

      // 拉到底部附近：底部翻页/操作控件立刻显示
      if (metrics.maxScrollExtent > 0 &&
          metrics.pixels >= metrics.maxScrollExtent - 4) {
        _cancelIdleTimer();
        if (!controlsVisible.value) controlsVisible.value = true;
        return false;
      }

      // 忽略弹簧越界回弹阶段的反向 delta，防止回弹时闪烁
      if (metrics.outOfRange) return false;

      if (delta > 0) {
        // 向下滚动（内容上移）
        if (_accumulatedDelta < 0) _accumulatedDelta = 0;
        _accumulatedDelta += delta;
        if (_accumulatedDelta >= hideThreshold &&
            metrics.pixels > topRevealOffset) {
          _cancelIdleTimer();
          if (controlsVisible.value) controlsVisible.value = false;
          if (appBarVisible.value) appBarVisible.value = false;
          _accumulatedDelta = 0;
        }
      } else {
        // 向上滚动（内容下移）
        if (_accumulatedDelta > 0) _accumulatedDelta = 0;
        _accumulatedDelta += delta;
        if (_accumulatedDelta <= -showThreshold) {
          showAll();
        }
      }
    }

    return false;
  }

  void _scheduleIdleReveal() {
    _cancelIdleTimer();
    _idleTimer = Timer(idleRevealDelay, () {
      if (_disposed) return;
      if (!controlsVisible.value) {
        controlsVisible.value = true;
      }
    });
  }

  void _cancelIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  void dispose() {
    _disposed = true;
    _cancelIdleTimer();
    controlsVisible.dispose();
    appBarVisible.dispose();
  }
}
