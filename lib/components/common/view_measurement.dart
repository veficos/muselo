import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import '../../utils/view_measurement.dart';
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
  RenderObject createRenderObject(BuildContext context) => _MeasurementRoot();
}

class _MeasurementRoot extends RenderProxyBox {}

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
  _Geometry(this.pixels, this.view, {this.bounds, this.rootBounds});
  bool same(_Geometry? other) =>
      other != null &&
      identical(view, other.view) &&
      List.generate(4, (i) => pixels[i] == other.pixels[i]).every((v) => v);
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
    );
  }
}

/// A paint transform step. Viewport steps retain the offset represented by
/// their layout matrix so a later measure can apply the current scroll.
class _TransformSnapshot {
  _TransformSnapshot(this.matrix, this.offset, this.pixels, this.direction);
  final List<double> matrix;
  final ViewportOffset? offset;
  final double? pixels;
  final AxisDirection? direction;

  double get delta =>
      offset == null || !offset!.hasPixels ? 0 : offset!.pixels - pixels!;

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
  final _native = <Object, _Geometry>{};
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
    _publish(tag, null);
    _scheduleBatch();
  }

  void _publish(Object tag, _Geometry? geometry) {
    queue.enqueueUpdate(() {
      if (geometry == null) {
        _native.remove(tag);
      } else {
        _native[tag] = geometry;
      }
    });
  }

  void measure(Object tag, MeasurementCallback callback) {
    final layout = _layoutGeometry[tag];
    final box = _targets[tag];
    if (layout != null &&
        box != null &&
        (layout.scrollChanged || _pendingScrollTargets.contains(tag))) {
      _pendingScrollTargets.add(tag);
      final previous = _lastSubmitted[tag];
      final scrolled = _root(box) == null ? null : layout.atCurrentScroll();
      if (scrolled == null ? previous != null : !scrolled.same(previous)) {
        _lastSubmitted[tag] = scrolled;
        _publish(tag, scrolled);
      }
    }
    queue.measure(tag, callback);
    _scheduleBatch();
  }

  _BoundsSnapshot _windowBounds(RenderBox box, double density) {
    final transforms = <_TransformSnapshot>[];
    RenderObject child = box;
    final root = box.owner!.rootNode;
    while (child.parent != null && !identical(child.parent, root)) {
      final parent = child.parent!;
      final transform = Matrix4.identity();
      parent.applyPaintTransform(child, transform);
      final viewport = parent is RenderViewportBase ? parent : null;
      final offset = viewport?.offset;
      final direction = viewport != null && child is RenderSliver
          ? applyGrowthDirectionToAxisDirection(
              viewport.axisDirection,
              child.constraints.growthDirection,
            )
          : null;
      if (!transform.isIdentity() || direction != null) {
        final scrolling = direction != null && offset != null && offset.hasPixels;
        transforms.add(
          _TransformSnapshot(
            transform.storage.toList(),
            scrolling ? offset : null,
            scrolling ? offset.pixels : null,
            direction,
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

  _MeasurementRoot? _root(_MeasurementBox box) {
    RenderObject? ancestor = box.parent;
    while (ancestor != null && ancestor is! _MeasurementRoot) {
      ancestor = ancestor.parent;
    }
    return ancestor is _MeasurementRoot ? ancestor : null;
  }

  _Geometry? _geometry(_MeasurementBox box) {
    if (!box.attached || !box.hasSize) return null;
    final ancestor = _root(box);
    if (ancestor == null || !ancestor.hasSize) return null;
    final density = box.view.devicePixelRatio;
    final bounds = _windowBounds(box, density);
    final root = _windowBounds(ancestor, density);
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
    );
  }

  void _submitGeometry() {
    var changed = false;
    for (final entry in _targets.entries) {
      final layout = _geometry(entry.value);
      final tag = entry.key;
      if (layout == null) {
        _layoutGeometry.remove(tag);
      } else {
        _layoutGeometry[tag] = layout;
      }
      _pendingScrollTargets.remove(tag);
      final geometry = layout;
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
