import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'virtual_list_controller.dart';
import 'virtual_list_window.dart';

class _VirtualRowKey extends ValueKey<String> {
  const _VirtualRowKey(super.value);
}

SliverChildBuilderDelegate virtualListDelegate({
  required List<String> rowKeys,
  required IndexedWidgetBuilder itemBuilder,
}) {
  final indices = {for (var i = 0; i < rowKeys.length; i++) rowKeys[i]: i};
  return SliverChildBuilderDelegate(
    (context, i) => KeyedSubtree(
      key: _VirtualRowKey(rowKeys[i]),
      child: itemBuilder(context, i),
    ),
    findChildIndexCallback: (key) =>
        key is _VirtualRowKey ? indices[key.value] : null,
    childCount: rowKeys.length,
    addAutomaticKeepAlives: false,
  );
}

/// FlatList's row key combines the keys in each multi-column row.
List<String> virtualListRowKeys(
  List<Map<String, dynamic>> items,
  int columns,
) => [
  for (var i = 0; i < items.length; i += columns)
    [
      for (var j = i; j < math.min(i + columns, items.length); j++)
        items[j]['id'],
    ].join(':'),
];

class VirtualizedListView extends ListView {
  VirtualizedListView({
    super.key,
    super.controller,
    super.padding,
    super.physics,
    required double extent,
    required List<String> rowKeys,
    required IndexedWidgetBuilder itemBuilder,
    this.initialCount = 12,
    this.batch = 4,
    this.window = 8,
  }) : super.custom(
         itemExtent: extent,
         semanticChildCount: rowKeys.length,
         childrenDelegate: virtualListDelegate(
           rowKeys: rowKeys,
           itemBuilder: itemBuilder,
         ),
       );

  final int initialCount, batch, window;

  @override
  Widget buildChildLayout(BuildContext context) => VirtualizedSliverList(
    delegate: childrenDelegate,
    extent: itemExtent!,
    initialCount: initialCount,
    batch: batch,
    window: window,
  );
}

/// Mounts the union of RN's initial cells and current viewport window. Gaps
/// contribute scroll extent but never create widgets or retain their callbacks.
class VirtualizedSliverList extends SliverMultiBoxAdaptorWidget {
  const VirtualizedSliverList({
    super.key,
    required super.delegate,
    required this.extent,
    this.initialCount = 12,
    this.batch = 4,
    this.window = 8,
    this.endThreshold = 2,
    this.onWindowChanged,
  });

  final double extent, endThreshold;
  final int initialCount, batch, window;
  final VoidCallback? onWindowChanged;

  @override
  SliverMultiBoxAdaptorElement createElement() => _VirtualListElement(this);

  @override
  RenderVirtualizedList createRenderObject(BuildContext context) =>
      RenderVirtualizedList(
        childManager: context as SliverMultiBoxAdaptorElement,
        configuration: this,
        position: Scrollable.of(context).position,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderVirtualizedList renderObject,
  ) {
    renderObject.position = Scrollable.of(context).position;
    renderObject.configuration = this;
  }
}

/// The standard element uses index - 1 as the insertion anchor. A render mask
/// can have gaps, so use the actual preceding mounted child supplied by layout.
/// Rebuilds, keyed moves, disposal, and element ownership stay with Flutter.
class _VirtualListElement extends SliverMultiBoxAdaptorElement {
  _VirtualListElement(super.widget);

  bool _creating = false;
  RenderBox? _after;

  @override
  void createChild(int index, {required RenderBox? after}) {
    assert(!_creating);
    _creating = true;
    _after = after;
    try {
      super.createChild(index, after: null);
    } finally {
      _creating = false;
      _after = null;
    }
  }

  @override
  void insertRenderObjectChild(RenderObject child, int slot) {
    if (_creating) {
      renderObject.insert(child as RenderBox, after: _after);
      assert(renderObject.indexOf(child) == slot);
    } else {
      super.insertRenderObjectChild(child, slot);
    }
  }

  @override
  void moveRenderObjectChild(RenderObject child, int oldSlot, int newSlot) {
    if (_creating) {
      renderObject.move(child as RenderBox, after: _after);
    } else {
      super.moveRenderObjectChild(child, oldSlot, newSlot);
    }
  }
}

class RenderVirtualizedList extends RenderSliverMultiBoxAdaptor {
  RenderVirtualizedList({
    required super.childManager,
    required VirtualizedSliverList configuration,
    required ScrollPosition position,
  }) : _configuration = configuration,
       _position = position {
    _window = VirtualListWindowController(onChanged: _windowChanged);
  }

  VirtualizedSliverList _configuration;
  ScrollPosition _position;
  late final VirtualListWindowController _window;

  bool _configurationChanged = true, _inLayout = false, _windowDirty = false;
  bool _metricsScheduled = false, _scrollScheduled = false;
  double? _layoutContent;

  ScrollPosition get position => _position;
  set position(ScrollPosition value) {
    if (identical(value, _position)) return;
    if (attached) _unbind();
    _position = value;
    if (attached) _bind();
  }

  set configuration(VirtualizedSliverList value) {
    _configuration = value;
    _configurationChanged = true;
    markNeedsLayout();
  }

  void _windowChanged() {
    _windowDirty = true;
    if (!_inLayout) markNeedsLayout();
  }

  /// Scroll offsets feed the window outside layout: pointer and ballistic
  /// updates are coalesced into one delivery after the current task.
  void _rawScroll() {
    if (_scrollScheduled) return;
    _scrollScheduled = true;
    scheduleMicrotask(_deliverScroll);
  }

  void _deliverScroll() {
    _scrollScheduled = false;
    if (!attached || geometry == null || !position.hasPixels) return;
    _window.onScroll(
      offset: position.pixels,
      visible: constraints.viewportMainAxisExtent,
      contentLength: _window.contentLength,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void _scrollingChanged() {
    if (!position.isScrollingNotifier.value) _window.momentumEnd();
  }

  void _configure(double contentLength) {
    final config = _configuration;
    _window.configure(
      count: childManager.childCount,
      initialCount: config.initialCount,
      batch: config.batch,
      window: config.window,
      extent: config.extent,
      endThreshold: config.endThreshold,
      visible: constraints.viewportMainAxisExtent,
      contentLength: contentLength,
      propsChanged: _configurationChanged,
    );
    _configurationChanged = false;
  }

  void _scheduleContentMetrics() {
    if (_metricsScheduled) return;
    _metricsScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _metricsScheduled = false;
      if (!attached) return;
      final viewport = parent;
      if (viewport is RenderViewport) {
        var length = 0.0;
        RenderSliver? sliver = viewport.firstChild;
        while (sliver != null) {
          length += sliver.geometry?.scrollExtent ?? 0;
          sliver = viewport.childAfter(sliver);
        }
        if (length != _window.contentLength) _configure(length);
      }
    });
  }

  void _bind() {
    position.addListener(_rawScroll);
    position.isScrollingNotifier.addListener(_scrollingChanged);
  }

  void _unbind() {
    position.removeListener(_rawScroll);
    position.isScrollingNotifier.removeListener(_scrollingChanged);
  }

  @override
  void performLayout() {
    childManager.didStartLayout();
    childManager.setDidUnderflow(false);
    final config = _configuration;
    final count = childManager.childCount;
    _inLayout = true;
    final oldCount = _window.count, oldVisible = _window.visible;
    final estimatedContent =
        count * config.extent + constraints.precedingScrollExtent;
    _configure(
      _layoutContent == estimatedContent
          ? _window.contentLength
          : estimatedContent,
    );
    _layoutContent = estimatedContent;
    final countChanged = oldCount != count;
    final metricsChanged = oldVisible != _window.visible;
    _scheduleContentMetrics();

    final regions = virtualListRegions(
      count: count,
      initialCount: config.initialCount,
      window: _window.cells,
    );
    bool contains(int index) =>
        regions.any((r) => index >= r.first && index <= r.last);
    invokeLayoutCallback<SliverConstraints>((_) {
      var child = firstChild;
      while (child != null) {
        final next = childAfter(child);
        if (!contains(indexOf(child))) childManager.removeChild(child);
        child = next;
      }
      RenderBox? previous;
      for (final region in regions) {
        for (var index = region.first; index <= region.last; index++) {
          var child = previous == null ? firstChild : childAfter(previous);
          if (child == null || indexOf(child) != index) {
            childManager.createChild(index, after: previous);
            child = previous == null ? firstChild : childAfter(previous);
          }
          assert(child != null && indexOf(child) == index);
          if (child == null) continue;
          final data = child.parentData! as SliverMultiBoxAdaptorParentData;
          data.layoutOffset = index * config.extent;
          child.layout(
            constraints.asBoxConstraints(
              minExtent: config.extent,
              maxExtent: config.extent,
            ),
          );
          previous = child;
        }
      }
    });
    final length = count * config.extent;
    geometry = SliverGeometry(
      scrollExtent: length,
      paintExtent: calculatePaintOffset(constraints, from: 0, to: length),
      cacheExtent: calculateCacheOffset(constraints, from: 0, to: length),
      maxPaintExtent: length,
      hasVisualOverflow:
          constraints.scrollOffset > 0 ||
          length > constraints.remainingPaintExtent,
    );
    childManager.setDidUnderflow(
      lastChild == null || indexOf(lastChild!) == count - 1,
    );
    childManager.didFinishLayout();
    _inLayout = false;
    final changed = _windowDirty;
    _windowDirty = false;
    if (changed || metricsChanged || countChanged) {
      config.onWindowChanged?.call();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _bind();
    _window.attach();
    _configurationChanged = true;
    markNeedsLayout();
  }

  @override
  void detach() {
    _unbind();
    _window.detach();
    super.detach();
  }

  @override
  void dispose() {
    _window.dispose();
    super.dispose();
  }
}
