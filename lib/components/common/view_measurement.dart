import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import '../../utils/view_measurement.dart';
import 'view_clipping.dart';
import 'native_clipping_graph.dart';
import 'native_paper_event_dispatcher.dart';
export '../../utils/view_measurement.dart'
    show ViewMeasurement, MeasurementCallback;

/// The handle follows the mounted native ref. Already queued callbacks retain
/// their own tag/result even when this handle is detached or attached again.
class ViewMeasurementHandle {
  Object? _tag;
  void measure(MeasurementCallback callback) {
    final tag = _tag;
    if (tag != null) _Measurements.instance.measure(tag, callback);
  }
}

class ViewMeasurementTarget extends SingleChildRenderObjectWidget {
  final ViewMeasurementHandle handle;
  const ViewMeasurementTarget({
    super.key,
    required this.handle,
    required super.child,
  });
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _MeasurementBox(handle, View.of(context));
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _MeasurementBox renderObject,
  ) {
    renderObject.view = View.of(context);
    renderObject.handle = handle;
  }
}

/// Each RNN ReactView and RN DialogRootViewGroup is a separate measure root.
/// Subtract its rounded window origin, without removing its scale/rotation.
class ViewMeasurementRoot extends SingleChildRenderObjectWidget {
  const ViewMeasurementRoot({super.key, required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _MeasurementRoot(View.of(context));
  @override
  void updateRenderObject(
    BuildContext context,
    covariant _MeasurementRoot renderObject,
  ) {
    renderObject.view = View.of(context);
  }
}

class _MeasurementRoot extends RenderProxyBox
    implements NativeMeasurementRootMarker {
  _MeasurementRoot(this._view);
  ui.FlutterView _view;
  NativePaperEventDispatcher? _dispatcher;

  set view(ui.FlutterView value) {
    _view = value;
    if (attached) _register();
  }

  void _register() {
    final dispatcher = NativePaperEventDispatcher.currentForScope;
    final previous = _dispatcher;
    if (previous != null && !identical(previous, dispatcher)) {
      unregisterNativeMeasurementRoot(root: this, dispatcher: previous);
    }
    _dispatcher = dispatcher;
    if (dispatcher == null) return;
    registerNativeMeasurementRoot(
      root: this,
      dispatcher: dispatcher,
      viewId: _view.viewId,
      density: () => _view.devicePixelRatio,
    );
  }

  @override
  void attach(PipelineOwner owner) {
    _register();
    super.attach(owner);
  }

  @override
  void detach() {
    final dispatcher = _dispatcher;
    if (dispatcher != null) {
      detachNativeMeasurementRoot(root: this, dispatcher: dispatcher);
    }
    super.detach();
  }

  @override
  void dispose() {
    final dispatcher = _dispatcher;
    if (dispatcher != null) {
      unregisterNativeMeasurementRoot(root: this, dispatcher: dispatcher);
    }
    _dispatcher = null;
    super.dispose();
  }
}

class _MeasurementBox extends RenderProxyBox {
  ViewMeasurementHandle _handle;
  ViewMeasurementHandle get handle => _handle;
  set handle(ViewMeasurementHandle value) {
    if (identical(value, _handle)) return;
    if (attached && identical(_handle._tag, tag)) _handle._tag = null;
    _handle = value;
    if (attached) _handle._tag = tag;
  }

  ui.FlutterView view;
  late Object tag;
  _MeasurementBox(this._handle, this.view);
  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    tag = Object();
    handle._tag = tag;
    _Measurements.instance.attach(this);
  }

  @override
  void detach() {
    _Measurements.instance.detach(this);
    if (identical(handle._tag, tag)) handle._tag = null;
    super.detach();
  }
}

class _Geometry {
  final List<int> pixels;
  final ui.FlutterView view;
  final _BoundsSnapshot? bounds, rootBounds;
  final int? clippingNode;
  final RenderObject? measurementRoot;
  final List<Object?>? transforms;
  _Geometry(
    this.pixels,
    this.view, {
    this.bounds,
    this.rootBounds,
    this.clippingNode,
    this.measurementRoot,
  }) : transforms = bounds == null || rootBounds == null
           ? null
           : [bounds.encode(), rootBounds.encode()];
  bool same(_Geometry? other) =>
      other != null &&
      identical(view, other.view) &&
      clippingNode == other.clippingNode &&
      identical(measurementRoot, other.measurementRoot) &&
      List.generate(4, (i) => pixels[i] == other.pixels[i]).every((v) => v) &&
      _sameGeometryValue(transforms, other.transforms);
  bool get scrollChanged =>
      (bounds?.scrollChanged ?? false) || (rootBounds?.scrollChanged ?? false);

  _Geometry atCurrentScroll() {
    final target = bounds, root = rootBounds;
    if (target == null || root == null) return this;
    if (!target.scrollChanged && !root.scrollChanged) return this;
    final rect = target.pixels, origin = root.pixels;
    return _Geometry(
      [
        (rect[0] - origin[0]).toSigned(32),
        (rect[1] - origin[1]).toSigned(32),
        rect[2],
        rect[3],
      ],
      view,
      bounds: target,
      rootBounds: root,
      clippingNode: clippingNode,
      measurementRoot: measurementRoot,
    );
  }
}

bool _sameGeometryValue(Object? left, Object? right) {
  if (left is List && right is List) {
    return left.length == right.length &&
        List.generate(
          left.length,
          (i) => _sameGeometryValue(left[i], right[i]),
        ).every((same) => same);
  }
  return left == right;
}

/// Native scroll steps retain the offset represented by their layout matrix.
/// The UI operation resolves that native lifetime's current offset. Unowned
/// viewports retain the existing Dart sampling path.
class _TransformSnapshot {
  _TransformSnapshot(
    this.matrix,
    this.offset,
    this.pixels,
    this.direction, {
    this.nativeScroll,
  });
  final List<double> matrix;
  final ViewportOffset? offset;
  final double? pixels;
  final AxisDirection? direction;
  final ({int target, int generation, double pixels})? nativeScroll;

  double get delta =>
      nativeScroll != null || offset == null || !offset!.hasPixels
      ? 0
      : offset!.pixels - pixels!;

  List<Object?> encode(double density) {
    final scroll = nativeScroll;
    if (scroll == null) return List<double>.of(currentMatrix);
    final horizontal = axisDirectionToAxis(direction!) == Axis.horizontal;
    final sign = switch (direction!) {
      AxisDirection.down || AxisDirection.right => -1.0,
      AxisDirection.up || AxisDirection.left => 1.0,
    };
    final sampledPixels = scroll.pixels * density;
    return [
      List<double>.of(matrix),
      scroll.target,
      scroll.generation,
      horizontal ? sampledPixels : 0.0,
      horizontal ? 0.0 : sampledPixels,
      horizontal ? sign : 0.0,
      horizontal ? 0.0 : sign,
    ];
  }

  List<double> get currentMatrix {
    final shift = delta;
    if (shift == 0) return matrix;
    final result = List<double>.of(matrix);
    switch (direction!) {
      case AxisDirection.down:
        result[13] -= shift;
      case AxisDirection.up:
        result[13] += shift;
      case AxisDirection.right:
        result[12] -= shift;
      case AxisDirection.left:
        result[12] += shift;
    }
    return result;
  }
}

class _BoundsSnapshot {
  _BoundsSnapshot(this.width, this.height, this.density, this.transforms);
  final double width, height, density;
  final List<_TransformSnapshot> transforms;
  bool get scrollChanged => transforms.any((step) => step.delta != 0);
  List<Object?> encode() => [
    width,
    height,
    density,
    [for (final step in transforms) step.encode(density)],
  ];
  List<int> get pixels {
    final bounds = ViewMeasurementBounds(width * density, height * density);
    for (final step in transforms) {
      bounds.transform(step.currentMatrix, density);
    }
    return bounds.pixels;
  }
}

class _Measurements with WidgetsBindingObserver {
  static final instance = _Measurements();
  final _targets = <Object, _MeasurementBox>{};
  final _lastSubmitted = <Object, _Geometry?>{};
  final _layoutGeometry = <Object, _Geometry>{};
  final _pendingScrollTargets = <Object>{};
  final _pendingNativeTargets = <Object>{};
  final _native = <Object, _Geometry>{};
  final _nativeOwners = <Object, (NativePaperEventDispatcher, int)>{};
  late final ViewMeasurementQueue queue;
  bool _batchScheduled = false;
  bool _geometryScheduled = false;
  int? _frame;

  _Measurements() {
    queue = ViewMeasurementQueue(
      read: (tag) {
        final value = _native[tag];
        return value == null
            ? const ViewMeasurement.missing()
            : ViewMeasurement.fromPixels(
                value.pixels,
                value.view.devicePixelRatio,
              );
      },
      scheduleUi: scheduleMicrotask,
      scheduleCallback: scheduleMicrotask,
      requestFrame: _requestFrame,
    );
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    if (binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed) {
      queue.resumeFrameCallback();
    }
    binding.addPersistentFrameCallback((_) => _scheduleGeometry());
  }

  void _scheduleGeometry() {
    if (_geometryScheduled) return;
    _geometryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _geometryScheduled = false;
      _submitGeometry();
    });
  }

  void _requestFrame() {
    if (!queue.hasMeasurements && !queue.hasPendingCreates) {
      scheduleMicrotask(queue.flushPendingBatches);
      return;
    }
    _frame ??= SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frame = null;
      final frameStart =
          SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
      queue.dispatchFrame(
        hasTimeForCreate: () => 16 - ((Timeline.now - frameStart) ~/ 1000) >= 8,
      );
    });
  }

  void _scheduleBatch() {
    if (_batchScheduled) return;
    _batchScheduled = true;
    scheduleMicrotask(() {
      _batchScheduled = false;
      queue.dispatchViewUpdates();
    });
  }

  void attach(_MeasurementBox box) {
    final tag = box.tag, view = box.view;
    _targets[tag] = box;
    final native = NativePaperEventDispatcher.currentForScope;
    if (native != null) {
      _nativeOwners[tag] = (native, native.createView(view.viewId, false));
      _pendingNativeTargets.add(tag);
      final root = _root(box, ignoreClipping: true);
      final clippingNode = root == null
          ? null
          : nativeClippingNodeForMeasurement(
              target: box,
              measurementRoot: root,
              dispatcher: native,
            );
      if (clippingNode != null && _nativeAncestryReady(box, native)) {
        final zero = _BoundsSnapshot(0, 0, view.devicePixelRatio, const []);
        final geometry = _Geometry(
          [0, 0, 0, 0],
          view,
          bounds: zero,
          rootBounds: zero,
          clippingNode: clippingNode,
          measurementRoot: root,
        );
        _lastSubmitted[tag] = geometry;
        _publish(tag, geometry);
        _pendingNativeTargets.remove(tag);
      }
      _scheduleGeometry();
      return;
    }
    final hasRoot = _root(box) != null;
    queue.enqueueCreate(() {
      if (hasRoot) _native[tag] = _Geometry([0, 0, 0, 0], view);
    });
    _scheduleBatch();
    _scheduleGeometry();
  }

  void detach(_MeasurementBox box) {
    final tag = box.tag;
    _targets.remove(tag);
    _lastSubmitted.remove(tag);
    _layoutGeometry.remove(tag);
    _pendingScrollTargets.remove(tag);
    _pendingNativeTargets.remove(tag);
    _publish(tag, null);
    _nativeOwners.remove(tag);
    _scheduleBatch();
  }

  void _publish(Object tag, _Geometry? geometry) {
    final owner = _nativeOwners[tag];
    if (owner != null) {
      final transforms = geometry?.transforms;
      if (transforms != null) {
        owner.$1.updateDynamicViewTransforms(
          owner.$2,
          geometry!.view.viewId,
          transforms,
          geometry.clippingNode!,
        );
        return;
      }
      owner.$1.updateView(
        owner.$2,
        geometry?.view.viewId ?? 0,
        geometry?.pixels,
      );
      return;
    }
    queue.enqueueUpdate(() {
      if (geometry == null) {
        _native.remove(tag);
      } else {
        _native[tag] = geometry;
      }
    });
  }

  void measure(Object tag, MeasurementCallback callback) {
    final owner = _nativeOwners[tag];
    final layout = owner != null && _pendingNativeTargets.contains(tag)
        ? null
        : _layoutGeometry[tag];
    final box = _targets[tag];
    if (layout != null &&
        box != null &&
        (layout.scrollChanged || _pendingScrollTargets.contains(tag))) {
      _pendingScrollTargets.add(tag);
      final previous = _lastSubmitted[tag];
      final scrolled = _root(box, ignoreClipping: owner != null) == null
          ? null
          : layout.atCurrentScroll();
      if (scrolled == null ? previous != null : !scrolled.same(previous)) {
        _lastSubmitted[tag] = scrolled;
        _publish(tag, scrolled);
      }
    }
    if (owner != null) {
      owner.$1.measureView(owner.$2, callback);
      return;
    }
    queue.measure(tag, callback);
    _scheduleBatch();
  }

  _BoundsSnapshot? _windowBounds(
    RenderBox box,
    double density, {
    NativePaperEventDispatcher? dispatcher,
    int? viewId,
  }) {
    final transforms = <_TransformSnapshot>[];
    RenderObject child = box;
    final root = box.owner!.rootNode;
    while (child.parent != null && !identical(child.parent, root)) {
      final parent = child.parent!;
      final transform = Matrix4.identity();
      parent.applyPaintTransform(child, transform);
      final viewport = parent is RenderViewportBase ? parent : null;
      final offset = viewport?.offset;
      var direction = viewport != null && child is RenderSliver
          ? applyGrowthDirectionToAxisDirection(
              viewport.axisDirection,
              child.constraints.growthDirection,
            )
          : null;
      ({int target, int generation, double pixels})? nativeScroll;
      if (dispatcher != null && parent is RenderAbstractViewport) {
        final step = nativeClippingScrollTransform(
          viewport: parent,
          dispatcher: dispatcher,
        );
        if (step != null) {
          final binding = step.binding;
          final sampledPixels = step.sampledPixels;
          if (binding == null ||
              sampledPixels == null ||
              !identical(binding.dispatcher, dispatcher) ||
              binding.identity.viewId != viewId) {
            return null;
          }
          direction = viewport != null && child is RenderSliver
              ? applyGrowthDirectionToAxisDirection(
                  step.axisDirection,
                  child.constraints.growthDirection,
                )
              : step.axisDirection;
          nativeScroll = (
            target: binding.identity.target,
            generation: binding.identity.generation,
            pixels: sampledPixels,
          );
        }
      }
      if (!transform.isIdentity() || direction != null) {
        transforms.add(
          _TransformSnapshot(
            transform.storage.toList(),
            direction != null && offset != null && offset.hasPixels
                ? offset
                : null,
            direction != null && offset != null && offset.hasPixels
                ? offset.pixels
                : null,
            direction,
            nativeScroll: nativeScroll,
          ),
        );
      }
      child = parent;
    }
    return _BoundsSnapshot(
      box.size.width,
      box.size.height,
      density,
      transforms,
    );
  }

  bool _nativeAncestryReady(
    _MeasurementBox box,
    NativePaperEventDispatcher dispatcher,
  ) {
    for (
      RenderObject? parent = box.parent;
      parent != null;
      parent = parent.parent
    ) {
      if (parent is! RenderAbstractViewport) continue;
      final step = nativeClippingScrollTransform(
        viewport: parent,
        dispatcher: dispatcher,
      );
      if (step == null) continue;
      final binding = step.binding;
      if (binding == null ||
          step.sampledPixels == null ||
          !identical(binding.dispatcher, dispatcher) ||
          binding.identity.viewId != box.view.viewId) {
        return false;
      }
    }
    return true;
  }

  _MeasurementRoot? _root(_MeasurementBox box, {bool ignoreClipping = false}) {
    RenderObject? ancestor = box.parent;
    while (ancestor != null && ancestor is! _MeasurementRoot) {
      if (!ignoreClipping &&
          ancestor is ViewClippingCellRenderBox &&
          !ancestor.allowsMeasurement(box.view.devicePixelRatio))
        return null;
      ancestor = ancestor.parent;
    }
    return ancestor is _MeasurementRoot ? ancestor : null;
  }

  _Geometry? _geometry(_MeasurementBox box) {
    if (!box.attached || !box.hasSize) return null;
    final ancestor = _root(box, ignoreClipping: true);
    if (ancestor == null || !ancestor.hasSize) return null;
    final density = box.view.devicePixelRatio;
    final dispatcher = _nativeOwners[box.tag]?.$1;
    int? clippingNode;
    if (dispatcher != null) {
      clippingNode = nativeClippingNodeForMeasurement(
        target: box,
        measurementRoot: ancestor,
        dispatcher: dispatcher,
      );
      if (clippingNode == null) return null;
    }
    final bounds = _windowBounds(
      box,
      density,
      dispatcher: dispatcher,
      viewId: box.view.viewId,
    );
    final root = _windowBounds(
      ancestor,
      density,
      dispatcher: dispatcher,
      viewId: box.view.viewId,
    );
    if (bounds == null || root == null) return null;
    final rect = bounds.pixels, origin = root.pixels;
    return _Geometry(
      [
        (rect[0] - origin[0]).toSigned(32),
        (rect[1] - origin[1]).toSigned(32),
        rect[2],
        rect[3],
      ],
      box.view,
      bounds: bounds,
      rootBounds: root,
      clippingNode: clippingNode,
      measurementRoot: dispatcher == null ? null : ancestor,
    );
  }

  void _submitGeometry() {
    commitViewClipping();
    var changed = false;
    for (final entry in _targets.entries) {
      final layout = _geometry(entry.value);
      final tag = entry.key;
      final native = _nativeOwners.containsKey(tag);
      if (layout == null) {
        _layoutGeometry.remove(tag);
        if (native) _pendingNativeTargets.add(tag);
      } else {
        _layoutGeometry[tag] = layout;
        _pendingNativeTargets.remove(tag);
      }
      _pendingScrollTargets.remove(tag);
      final geometry = native || _root(entry.value) != null ? layout : null;
      if (geometry == null) {
        if (!_lastSubmitted.containsKey(tag) || _lastSubmitted[tag] != null) {
          _lastSubmitted[tag] = null;
          _publish(tag, null);
          changed = true;
        }
        continue;
      }
      final unchanged = geometry.same(_lastSubmitted[tag]);
      _lastSubmitted[tag] = geometry;
      if (unchanged) continue;
      _publish(tag, geometry);
      changed = true;
    }
    if (changed) _scheduleBatch();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      queue.resumeFrameCallback();
    } else {
      if (_frame != null)
        SchedulerBinding.instance.cancelFrameCallbackWithId(_frame!);
      _frame = null;
      queue.pauseFrameCallback();
    }
  }
}
