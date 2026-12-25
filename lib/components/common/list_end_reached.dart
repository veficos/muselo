import 'package:flutter/widgets.dart';

import '../../utils/frame.dart';

/// 列表触底加载：滚到距底部不足 [threshold] 个视口高时调用 [onLoadMore]（仅当 [canLoad] 为 true）。
/// 内容或视口尺寸变化后也会检查，首屏不满一屏时无需滚动也能继续加载；同一内容长度只触发一次。
///
/// 构造时自动监听 [controller]；尺寸变化需把 [onMetrics] 挂到 NotificationListener 上。用完调用 [dispose]。
class ListEndReached {
  final ScrollController controller;
  final bool Function() canLoad;
  final VoidCallback onLoadMore;
  final double threshold;
  bool _scheduled = false;
  bool _disposed = false;
  double? _sentForExtent;

  ListEndReached({
    required this.controller,
    required this.canLoad,
    required this.onLoadMore,
    this.threshold = 0.5,
  }) {
    controller.addListener(schedule);
  }

  void _check() {
    if (!controller.hasClients) return;
    final p = controller.position;
    if (!p.hasContentDimensions) return;
    if (p.extentAfter > p.viewportDimension * threshold) {
      _sentForExtent = null;
      return;
    }
    if (_sentForExtent == p.maxScrollExtent) return;
    _sentForExtent = p.maxScrollExtent;
    if (canLoad()) onLoadMore();
  }

  /// 安排在本帧布局完成后检查（此时内容尺寸已更新），同一帧内多次调用只检查一次。
  void schedule() {
    if (_disposed || _scheduled) return;
    _scheduled = true;
    requestLayoutFrame(() {
      _scheduled = false;
      if (!_disposed) _check();
    });
  }

  /// 作为 `NotificationListener<ScrollMetricsNotification>` 的回调；不拦截通知。
  bool onMetrics(ScrollMetricsNotification notification) {
    if (notification.metrics.axis == Axis.vertical) schedule();
    return false;
  }

  void dispose() {
    _disposed = true;
    controller.removeListener(schedule);
  }
}
