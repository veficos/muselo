import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../utils/view_measurement.dart';
import 'native_scroll_events.dart';
import 'native_scroll_bridge.dart';
import 'native_scroll_binding.dart';
import 'native_paper_event_dispatcher.dart';
import 'native_scroll_gestures.dart';
import 'native_scroll_lifecycle.dart';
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

  VirtualizedListView._withController(
    VirtualizedListView source,
    ScrollController controller,
  ) : initialCount = source.initialCount,
      batch = source.batch,
      window = source.window,
      super.custom(
        controller: controller,
        padding: source.padding,
        physics: source.physics,
        itemExtent: source.itemExtent,
        semanticChildCount: source.semanticChildCount,
        childrenDelegate: source.childrenDelegate,
      );

  final int initialCount, batch, window;

  @override
  Widget build(BuildContext context) =>
      controller == null &&
          NativeScrollBridge.current.dispatcher is NativePaperEventDispatcher
      ? _DefaultNativeListController(list: this)
      : VirtualListScrollEvents(child: super.build(context));

  @override
  Widget buildViewport(
    BuildContext context,
    ViewportOffset offset,
    AxisDirection axisDirection,
    List<Widget> slivers,
  ) => NativeScrollOwner(
    child: super.buildViewport(context, offset, axisDirection, slivers),
  );

  @override
  Widget buildChildLayout(BuildContext context) => VirtualizedSliverList(
    delegate: childrenDelegate,
    extent: itemExtent!,
    initialCount: initialCount,
    batch: batch,
    window: window,
  );
}

class _DefaultNativeListController extends StatefulWidget {
  const _DefaultNativeListController({required this.list});
  final VirtualizedListView list;
  @override
  State<_DefaultNativeListController> createState() =>
      _DefaultNativeListControllerState();
}

class _DefaultNativeListControllerState
    extends State<_DefaultNativeListController> {
  final _controller = NativeScrollController();
  @override
  Widget build(BuildContext context) =>
      VirtualizedListView._withController(widget.list, _controller);
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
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
  RenderVirtualizedList createRenderObject(BuildContext context) {
    final owner = Scrollable.of(context);
    final view = View.of(context);
    final binding = NativeScrollBridge.current.acquireScrollBinding(
      owner: owner,
      mountLease: context,
      position: owner.position,
      viewId: view.viewId,
    );
    return RenderVirtualizedList(
      childManager: context as SliverMultiBoxAdaptorElement,
      configuration: this,
      position: owner.position,
      density: view.devicePixelRatio,
      viewId: view.viewId,
      nativeBinding: binding,
      nativeOwner: owner,
      nativeMountLease: context,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderVirtualizedList renderObject,
  ) {
    final owner = Scrollable.of(context);
    renderObject.updateNativeOwner(owner, context, View.of(context).viewId);
    renderObject.position = Scrollable.of(context).position;
    renderObject.density = View.of(context).devicePixelRatio;
    renderObject.viewId = View.of(context).viewId;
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

final _virtualLists = <ScrollPosition, Set<RenderVirtualizedList>>{};

class VirtualListScrollEvents extends StatefulWidget {
  const VirtualListScrollEvents({super.key, required this.child});
  final Widget child;
  @override
  State<VirtualListScrollEvents> createState() =>
      _VirtualListScrollEventsState();
}

class _VirtualListScrollEventsState extends State<VirtualListScrollEvents> {
  final _positions = <NativeScrollGesturePosition>{};
  @override
  Widget build(BuildContext context) => Listener(
    onPointerCancel: (_) {
      for (final position in _positions) {
        position.recordPointerCancel();
      }
    },
    child: NotificationListener<NativeScrollGestureNotification>(
      onNotification: (event) {
        _positions.removeWhere((p) => !_virtualLists.containsKey(p));
        if (event.position is NativeScrollGesturePosition) {
          _positions.add(event.position as NativeScrollGesturePosition);
        }
        final owners = [...?_virtualLists[event.position]];
        final bindings = <NativeScrollBinding>{};
        for (final list in owners) {
          final binding = list.nativeBinding;
          if (binding == null) {
            list.scrollGesture(event);
          } else if (bindings.add(binding)) {
            binding.scrollGesture(event);
          }
        }
        return owners.isNotEmpty;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (event) {
          if (event.depth != 0) return false;
          final origin = event.context;
          if (origin == null) return false;
          final ScrollableState? scrollable =
              origin is StatefulElement && origin.state is ScrollableState
              ? origin.state as ScrollableState
              : Scrollable.maybeOf(origin);
          final bindings = <NativeScrollBinding>{};
          for (final list in [...?_virtualLists[scrollable?.position]]) {
            final binding = list.nativeBinding;
            if (binding == null) {
              list.scrollNotification(event);
            } else if (bindings.add(binding)) {
              binding.scrollNotification(event);
            }
          }
          return false;
        },
        child: widget.child,
      ),
    ),
  );
}

class RenderVirtualizedList extends RenderSliverMultiBoxAdaptor {
  RenderVirtualizedList({
    required super.childManager,
    required VirtualizedSliverList configuration,
    required ScrollPosition position,
    required this.density,
    this.viewId,
    NativeScrollBinding? nativeBinding,
    Object? nativeOwner,
    Object? nativeMountLease,
  }) : _configuration = configuration,
       _position = position,
       _nativeBinding = nativeBinding,
       _nativeOwner = nativeOwner,
       _nativeMountLease = nativeMountLease {
    _bridge = NativeScrollBridge.current;
    _window = VirtualListWindowController(onChanged: _windowChanged);
    if (nativeBinding == null) _createFallbackProducer();
  }

  void _createFallbackProducer() {
    _target = _bridge.register(_deliver);
    _fallbackEvents = _bridge.createEvents(_target!);
    _fallbackLifecycle = NativeScrollLifecycle(
      events: _fallbackEvents!,
      scheduleFrame: scheduleNativeScrollFrame,
      prepareEvent: _setEventMetrics,
    );
  }

  VirtualizedSliverList _configuration;
  ScrollPosition _position;
  double density;
  int? viewId;
  late final NativeScrollBridge _bridge;
  int? _target;
  late final VirtualListWindowController _window;
  NativeScrollBinding? _nativeBinding;
  Object? _nativeOwner, _nativeMountLease;
  NativeScrollEvents? _fallbackEvents;
  NativeScrollLifecycle? _fallbackLifecycle;
  NativeScrollEvents get _events => _nativeBinding?.events ?? _fallbackEvents!;
  NativeScrollLifecycle get _lifecycle =>
      _nativeBinding?.lifecycle ?? _fallbackLifecycle!;
  NativeScrollBinding? get nativeBinding => _nativeBinding;
  set nativeBinding(NativeScrollBinding? value) {
    if (identical(value, _nativeBinding)) return;
    if (attached) _unbind();
    _fallbackLifecycle?.dispose();
    if (_target case final target?) _bridge.unregister(target);
    _target = null;
    _fallbackLifecycle = null;
    _fallbackEvents = null;
    _nativeBinding = value;
    if (value == null) _createFallbackProducer();
    if (attached) _bind();
  }

  void updateNativeOwner(ScrollableState owner, Object lease, int viewId) {
    if (!identical(_nativeOwner, owner) ||
        !identical(_nativeMountLease, lease)) {
      _releaseNativeLease();
      _nativeOwner = owner;
      _nativeMountLease = lease;
    }
    nativeBinding = _bridge.acquireScrollBinding(
      owner: owner,
      mountLease: lease,
      position: owner.position,
      viewId: viewId,
    );
  }

  void _releaseNativeLease() {
    final owner = _nativeOwner, lease = _nativeMountLease;
    if (owner != null && lease != null) {
      _bridge.releaseScrollBinding(owner: owner, mountLease: lease);
    }
    _nativeOwner = null;
    _nativeMountLease = null;
  }

  bool _configurationChanged = true, _inLayout = false, _windowDirty = false;
  bool _metricsScheduled = false;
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

  void _deliver(NativeScrollEvent event) {
    final data = event.data;
    switch (event.type) {
      case NativeScrollEventType.scroll:
        _window.onScroll(
          offset: data['contentOffset']['y'],
          visible: data['layoutMeasurement']['height'],
          contentLength: data['contentSize']['height'],
          timestamp: _bridge.wallTime,
        );
      case NativeScrollEventType.endDrag:
        _window.endDrag(data['velocity']['y']);
      case NativeScrollEventType.momentumEnd:
        _window.momentumEnd();
      case NativeScrollEventType.beginDrag:
      case NativeScrollEventType.momentumBegin:
        break;
    }
  }

  int _pixel(double value) => measurementRoundPixel(value * density);
  void _setEventMetrics() {
    final binding = _nativeBinding;
    if (binding != null) {
      binding.configureMetrics(
        density: density,
        viewportWidth: constraints.crossAxisExtent,
        viewportHeight: constraints.viewportMainAxisExtent,
        contentWidth: constraints.crossAxisExtent,
        contentHeight: _window.contentLength,
      );
      return;
    }
    _events.density = density;
    _events.viewId = viewId;
    _events.y = _pixel(position.hasPixels ? position.pixels : 0);
    _events.width = _pixel(constraints.crossAxisExtent);
    _events.height = _pixel(constraints.viewportMainAxisExtent);
    _events.contentWidth = _events.width;
    _events.contentHeight = _pixel(_window.contentLength);
  }

  void _rawScroll() {
    if (_nativeBinding != null) return;
    if (geometry == null) return;
    final previousPixel = _events.y;
    _setEventMetrics();
    if (_events.y != previousPixel) _lifecycle.scrollChanged();
  }

  void scrollNotification(ScrollNotification event) {
    if (_nativeBinding case final binding?) {
      binding.scrollNotification(event);
      return;
    }
    if (geometry == null) return;
    _setEventMetrics();
    if (event is ScrollUpdateNotification && (event.scrollDelta ?? 0) == 0) {
      _lifecycle.scrollChanged();
    }
  }

  void scrollGesture(NativeScrollGestureNotification event) {
    if (_nativeBinding case final binding?) {
      binding.scrollGesture(event);
      return;
    }
    if (geometry == null) return;
    _setEventMetrics();
    switch (event.phase) {
      case NativeScrollGesturePhase.down:
        _lifecycle.down();
      case NativeScrollGesturePhase.begin:
        _lifecycle.beginDrag();
      case NativeScrollGesturePhase.up:
        _lifecycle.up(
          event.velocity.dx * density / 1000,
          event.velocity.dy * density / 1000,
        );
      case NativeScrollGesturePhase.cancel:
        _lifecycle.cancelDrag();
    }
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
        if (_nativeBinding != null) _setEventMetrics();
      }
    });
  }

  void _bind() {
    (_virtualLists[position] ??= {}).add(this);
    if (_nativeBinding case final binding?) {
      binding.subscribe(this, _deliver);
    } else {
      position.addListener(_rawScroll);
    }
  }

  void _unbind() {
    position.removeListener(_rawScroll);
    _nativeBinding?.unsubscribe(this);
    final lists = _virtualLists[position];
    lists?.remove(this);
    if (lists?.isEmpty ?? false) _virtualLists.remove(position);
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
    if (_nativeBinding != null) _setEventMetrics();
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
    final binding = _nativeBinding;
    if (binding != null && position.hasPixels) {
      RenderObject? viewport = parent;
      while (viewport != null && viewport is! RenderViewportBase) {
        viewport = viewport.parent;
      }
      if (viewport is RenderViewportBase &&
          identical(viewport.offset, position)) {
        binding.bridge.recordViewportLayout(
          viewport: viewport,
          binding: binding,
          logicalOffset: position.pixels,
          density: density,
        );
      }
    }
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
    _fallbackLifecycle?.dispose();
    super.detach();
  }

  @override
  void dispose() {
    _window.dispose();
    _fallbackLifecycle?.dispose();
    if (_target case final target?) _bridge.unregister(target);
    _releaseNativeLease();
    super.dispose();
  }
}
