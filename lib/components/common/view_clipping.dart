import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../utils/view_measurement.dart';
import 'native_view_clipping.dart';
import 'native_scroll_gestures.dart';
import 'native_scroll_bridge.dart';
import 'native_scroll_binding.dart';
import 'native_clipping_graph.dart';

part 'scroll_view_clipping.dart';

/// The visible rectangle of a list with RN removeClippedSubviews enabled.
/// Apply only to those lists: drawing clips and ScrollViews do not imply this
/// native parent-chain behavior. Cells retain their Flutter state and refs.
class ViewClippingViewport extends SingleChildRenderObjectWidget {
  final bool enabled;
  final ScrollController? scrollController;
  const ViewClippingViewport({
    super.key,
    this.enabled = true,
    this.scrollController,
    required super.child,
  });
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _ClippingViewport(enabled)..configureScroll(
        scrollController,
        View.of(context).devicePixelRatio,
        Scrollable.maybeOf(context)?.position,
        View.of(context).viewId,
      );
  @override
  void updateRenderObject(
    BuildContext context,
    _ClippingViewport renderObject,
  ) {
    renderObject.enabled = enabled;
    renderObject.configureScroll(
      scrollController,
      View.of(context).devicePixelRatio,
      Scrollable.maybeOf(context)?.position,
      View.of(context).viewId,
    );
  }
}

class _ClippingViewport extends RenderProxyBox
    implements NativeClippingViewportMarker {
  bool enabled;
  _ClippingViewport(this.enabled);
  _ScrollClippingBinding? scrollBinding;

  void configureScroll(
    ScrollController? controller,
    double density,
    ScrollPosition? ancestorPosition,
    int viewId,
  ) {
    if (!identical(scrollBinding?.controller, controller)) {
      scrollBinding?.dispose();
      scrollBinding = controller == null
          ? null
          : _ScrollClippingBinding(this, controller);
    }
    scrollBinding?.configure(density, ancestorPosition, viewId);
  }

  @override
  bool get nativeClippingEnabled => enabled;
  @override
  NativeScrollBinding? get nativeClippingBinding =>
      scrollBinding?.nativeBinding;
  @override
  ScrollPosition? get nativeClippingPosition {
    final controller = scrollBinding?.controller;
    return controller != null && controller.positions.length == 1
        ? controller.position
        : null;
  }

  @override
  RenderObject? get nativeClippingActualViewport =>
      scrollBinding?.findActualViewport();
  @override
  void prepareNativeClipping() => scrollBinding?.ensureNativeBinding();

  @override
  void performLayout() {
    super.performLayout();
    scrollBinding?.recordNativeLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (scrollBinding != null) _scrollClippingBindings.add(scrollBinding!);
  }

  @override
  void detach() {
    detachNativeClippingRenderObject(this);
    if (scrollBinding != null) _scrollClippingBindings.remove(scrollBinding!);
    super.detach();
  }

  @override
  void dispose() {
    scrollBinding?.dispose();
    disposeNativeClippingRenderObject(this);
    super.dispose();
  }

  Rect measurementClip(double density) {
    int pixel(double value) => measurementRoundPixel(value * density);
    final drawingRect = Rect.fromLTRB(
      0,
      0,
      pixel(size.width).toDouble(),
      pixel(size.height).toDouble(),
    );
    if (!enabled) return drawingRect;
    RenderObject? ancestor = parent;
    while (ancestor != null &&
        ancestor is! _ClippingViewport &&
        ancestor is! NativeMeasurementRootMarker) {
      if (ancestor is ViewClippingCellRenderBox &&
          !ancestor.allowsMeasurement(density)) {
        return Rect.zero;
      }
      ancestor = ancestor.parent;
    }
    if (ancestor is! _ClippingViewport ||
        !ancestor.enabled ||
        !ancestor.hasSize) {
      return drawingRect;
    }
    final parentClip = ancestor.measurementClip(density);
    final offset = MatrixUtils.transformPoint(
      getTransformTo(ancestor),
      Offset.zero,
    );
    final left = pixel(offset.dx).toDouble();
    final top = pixel(offset.dy).toDouble();
    final right = pixel(offset.dx + size.width).toDouble();
    final bottom = pixel(offset.dy + size.height).toDouble();
    if (!(left < parentClip.right &&
        right > parentClip.left &&
        top < parentClip.bottom &&
        bottom > parentClip.top)) {
      return Rect.zero;
    }
    return Rect.fromLTRB(
      (parentClip.left > left ? parentClip.left : left) - left,
      (parentClip.top > top ? parentClip.top : top) - top,
      (parentClip.right < right ? parentClip.right : right) - left,
      (parentClip.bottom < bottom ? parentClip.bottom : bottom) - top,
    );
  }
}

/// Wrap the entire FlatList cell, outside transforms of its contents. Native
/// clipping uses the cell layout, not the measured button's transformed bounds.
class ViewClippingCell extends SingleChildRenderObjectWidget {
  final bool layoutAnimationActive;
  const ViewClippingCell({
    super.key,
    this.layoutAnimationActive = false,
    required super.child,
  });
  @override
  RenderObject createRenderObject(BuildContext context) =>
      ViewClippingCellRenderBox(layoutAnimationActive);
  @override
  void updateRenderObject(
    BuildContext context,
    ViewClippingCellRenderBox renderObject,
  ) {
    renderObject.layoutAnimationActive = layoutAnimationActive;
  }
}

class ViewClippingCellRenderBox extends RenderProxyBox
    implements NativeClippingCellMarker {
  bool layoutAnimationActive;
  bool _retained = true;
  bool _registered = true;
  bool? _enabled;
  _ClippingViewport? _viewport;
  ViewClippingCellRenderBox(this.layoutAnimationActive);

  @override
  bool get nativeClippingAnimationActive => layoutAnimationActive;

  @override
  void detach() {
    detachNativeClippingRenderObject(this);
    super.detach();
  }

  @override
  void dispose() {
    disposeNativeClippingRenderObject(this);
    super.dispose();
  }

  bool allowsMeasurement(double density) {
    RenderObject? ancestor = parent;
    while (ancestor != null &&
        ancestor is! _ClippingViewport &&
        ancestor is! NativeMeasurementRootMarker) {
      ancestor = ancestor.parent;
    }
    if (ancestor is! _ClippingViewport) return true;
    if (ancestor.scrollBinding != null) {
      return ancestor.scrollBinding!.cells[this]?.hasRoot ?? true;
    }
    if (!hasSize || !ancestor.hasSize) return _retained;
    if (!identical(_viewport, ancestor)) {
      _viewport = ancestor;
      _retained = true;
      _registered = true;
      _enabled = null;
    }
    final previousEnabled = _enabled;
    _enabled = ancestor.enabled;
    if (!ancestor.enabled && previousEnabled != true) return _retained;
    if (ancestor.enabled && previousEnabled == false) {
      _registered = _retained;
    }
    if (!_registered) return _retained;
    final offset = MatrixUtils.transformPoint(
      getTransformTo(ancestor),
      Offset.zero,
    );
    int pixel(double value) => measurementRoundPixel(value * density);
    final left = pixel(offset.dx), top = pixel(offset.dy);
    final right = pixel(offset.dx + size.width);
    final bottom = pixel(offset.dy + size.height);
    final clip = ancestor.measurementClip(density);
    final intersects =
        left < clip.right &&
        right > clip.left &&
        top < clip.bottom &&
        bottom > clip.top;
    if (intersects) {
      _retained = true;
    } else if (_retained && !layoutAnimationActive) {
      _retained = false;
    }
    return _retained;
  }
}
