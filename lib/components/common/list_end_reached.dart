import 'package:flutter/widgets.dart';
import 'package:flutter/rendering.dart';

import '../../utils/frame.dart';

/// RN FlatList checks its end threshold after content/viewport layout as well
/// as scrolling. This also lets a short page load more without a scroll gesture.
class ListEndReached {
  final ScrollController controller;

  /// Number of virtualized data rows (one row may contain multiple columns).
  final int Function() itemCount;
  final bool Function() canLoad;
  final VoidCallback onLoadMore;
  final double threshold;
  final bool deferEmptyWindowGrowth;

  /// Actual laid-out footer extent, separate from variable row estimates.
  /// Equal-height label changes and refresh-state changes without a footer
  /// do not produce a new content-size event.
  final double Function()? footerExtent;
  int? _previousRows;
  (int, double, double, double)? _pendingWindowMetrics;
  bool _scheduled = false;
  bool _disposed = false;
  double _sentEndForContentLength = 0;

  ListEndReached({
    required this.controller,
    required this.itemCount,
    required this.canLoad,
    required this.onLoadMore,
    this.threshold = 0.5,
    this.deferEmptyWindowGrowth = false,
    this.footerExtent,
  }) {
    controller.addListener(schedule);
  }

  void reset() {}

  (double, bool)? _layoutMetrics() {
    RenderViewportBase? viewport;
    void visit(RenderObject object) {
      if (viewport != null) return;
      if (object is RenderViewportBase) {
        viewport = object;
      } else {
        object.visitChildren(visit);
      }
    }

    final root = controller.position.context.notificationContext
        ?.findRenderObject();
    if (root == null) return null;
    visit(root);
    final target = viewport;
    if (target == null) return null;
    var length = 0.0;
    var endRendered = true;
    void checkRows(RenderObject object) {
      if (object is RenderSliverMultiBoxAdaptor) {
        final last = object.lastChild;
        if (itemCount() > 0 &&
            (last == null || object.indexOf(last) < itemCount() - 1)) {
          endRendered = false;
        }
      } else if (object is RenderSliver) {
        object.visitChildren(checkRows);
      }
    }

    var child = target.firstChild;
    while (child != null) {
      final geometry = child.geometry;
      if (geometry == null) return null;
      length += geometry.scrollExtent;
      checkRows(child);
      child = target.childAfter(child);
    }
    return (length, endRendered);
  }

  void _check() {
    if (!controller.hasClients || !controller.position.hasContentDimensions) {
      return;
    }
    final p = controller.position;
    final metrics = _layoutMetrics();
    if (metrics == null) return;
    final (contentLength, endRendered) = metrics;
    if (deferEmptyWindowGrowth) {
      final rows = itemCount();
      final event = (
        rows,
        p.viewportDimension,
        p.pixels,
        footerExtent?.call() ?? 0.0,
      );
      final grewFromEmpty = _previousRows == 0 && rows > 0;
      _previousRows = rows;
      if (grewFromEmpty) _pendingWindowMetrics = event;
      if (rows > 0 && _pendingWindowMetrics == event) return;
      _pendingWindowMetrics = null;
    }
    var distance = contentLength - p.viewportDimension - p.pixels;
    if (distance < 0.001) distance = 0;
    if (distance > p.viewportDimension * threshold) {
      _sentEndForContentLength = 0;
      return;
    }
    if (!endRendered || _sentEndForContentLength == contentLength) return;
    _sentEndForContentLength = contentLength;
    if (canLoad()) onLoadMore();
  }

  void schedule() {
    if (_disposed || _scheduled) return;
    _scheduled = true;
    requestLayoutFrame(() {
      _scheduled = false;
      if (!_disposed) _check();
    });
  }

  bool onMetrics(ScrollMetricsNotification notification) {
    if (notification.metrics.axis == Axis.vertical) schedule();
    return false;
  }

  void dispose() {
    _disposed = true;
    controller.removeListener(schedule);
  }
}
