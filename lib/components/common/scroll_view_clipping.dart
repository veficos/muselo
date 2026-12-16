part of 'view_clipping.dart';

final _scrollClippingBindings = <_ScrollClippingBinding>{};

/// Commit native clipping events after Flutter layout, before measurement
/// mirrors are submitted. A measurement itself never refreshes these caches.
void commitViewClipping() {
  final bindings =
      _scrollClippingBindings.where((b) => b.viewport.attached).toList()
        ..sort((a, b) => a.viewport.depth.compareTo(b.viewport.depth));
  for (final binding in bindings) {
    binding.commit();
  }
  commitNativeClippingGraphs();
}

/// Preserve the requested offset when native content has not been laid out.
/// Normal ScrollController.jumpTo discards that request after extent correction.
class NativeClippingScrollController extends NativeScrollController {
  NativeClippingScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
    super.onAttach,
    super.onDetach,
  });

  _ScrollClippingBinding? _binding;
  int _commandPixel(double value, double density) => measurementRoundPixel(
    measurementFloat32(value) * measurementFloat32(density),
  );
  @override
  void jumpTo(double value) {
    final binding = _binding;
    binding?.ensureNativeBinding();
    final native = binding?.nativeBinding;
    if (native != null) {
      final horizontal =
          axisDirectionToAxis(controllerAxis(native)) == Axis.horizontal;
      native.enqueueCommand('scrollTo', [
        horizontal ? value : 0.0,
        horizontal ? 0.0 : value,
        false,
      ]);
      return;
    }
    binding?.commit();
    if (binding == null || !binding.initialized) {
      super.jumpTo(value);
      return;
    }
    binding.scroll.scrollTo(0, _commandPixel(value, binding.density));
    super.jumpTo(binding.scroll.scrollY / binding.density);
  }

  @override
  void nativeSmoothScrollTo(double value) {
    _binding?.ensureNativeBinding();
    super.nativeSmoothScrollTo(value);
  }

  @override
  Future<void> animateTo(
    double offset, {
    required Duration duration,
    required Curve curve,
  }) {
    final binding = _binding;
    final destination = binding == null
        ? offset
        : _commandPixel(offset, binding.density) / binding.density;
    return super.animateTo(destination, duration: duration, curve: curve);
  }

  AxisDirection controllerAxis(NativeScrollBinding binding) =>
      binding.position?.axisDirection ?? AxisDirection.down;
}

/// A non-collapsible native content group when it has an explicit RenderBox.
/// Sliver lists obtain the same content extent from their sliver geometry.
class ViewClippingContent extends SingleChildRenderObjectWidget {
  final bool enabled;
  const ViewClippingContent({
    super.key,
    this.enabled = true,
    required super.child,
  });
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _ClippingContent(enabled);
  @override
  void updateRenderObject(BuildContext context, _ClippingContent renderObject) {
    renderObject.enabled = enabled;
  }
}

class _ClippingContent extends RenderProxyBox
    implements NativeClippingContentMarker {
  bool enabled;
  _ClippingContent(this.enabled);
  @override
  bool get nativeClippingContentEnabled => enabled;
}

class _ScrollClippingBinding {
  final _ClippingViewport viewport;
  final ScrollController controller;
  late final NativeClippingNode root, ancestor, scroll, content;
  final cells = <ViewClippingCellRenderBox, NativeClippingNode>{};
  double density = 1;
  int viewId = 0;
  NativeScrollBinding? nativeBinding;
  NativeScrollBridge? _nativeBridge;
  Object? _nativeOwner;
  RenderObject? _nativeViewport;
  bool initialized = false;
  ScrollPosition? ancestorPosition;
  double? _ancestorOffset;
  NativeClipRect? _ancestorClip;
  bool _ancestorEnabled = false;

  int _now() =>
      SchedulerBinding.instance.currentSystemFrameTimeStamp.inMilliseconds;
  int pixel(double value) => measurementRoundPixel(value * density);

  _ScrollClippingBinding(this.viewport, this.controller) {
    root = NativeClippingNode(
      kind: NativeClippingKind.root,
      nowMilliseconds: _now,
    );
    ancestor = NativeClippingNode(nowMilliseconds: _now);
    scroll = NativeClippingNode(
      kind: NativeClippingKind.scroll,
      nowMilliseconds: _now,
    );
    content = NativeClippingNode(nowMilliseconds: _now);
    root.addChild(ancestor);
    ancestor.addChild(scroll);
    scroll.addChild(content);
    if (controller is NativeClippingScrollController) {
      (controller as NativeClippingScrollController)._binding = this;
    }
    if (viewport.attached) _scrollClippingBindings.add(this);
  }

  void configure(
    double nextDensity,
    ScrollPosition? nextAncestorPosition,
    int nextViewId,
  ) {
    density = nextDensity;
    ancestorPosition = nextAncestorPosition;
    viewId = nextViewId;
  }

  void ensureNativeBinding() {
    if (!controller.hasClients || controller.positions.length != 1) return;
    final position = controller.position;
    final owner = position.context;
    if (owner is! ScrollableState) return;
    if (_nativeOwner != null && !identical(_nativeOwner, owner))
      releaseNativeBinding();
    final bridge = _nativeBridge ?? NativeScrollBridge.current;
    final binding = bridge.acquireScrollBinding(
      owner: owner,
      mountLease: this,
      position: position,
      viewId: viewId,
    );
    if (binding == null) return;
    _nativeBridge = bridge;
    _nativeOwner = owner;
    nativeBinding = binding;
  }

  RenderObject? findActualViewport() {
    if (controller.positions.length != 1) return null;
    final position = controller.position;
    final ownerRender = position.context.notificationContext
        ?.findRenderObject();
    if (ownerRender == null) return null;
    RenderObject? ancestor = ownerRender;
    while (ancestor != null && !identical(ancestor, viewport)) {
      ancestor = ancestor.parent;
    }
    if (ancestor == null) return null;
    RenderObject? actual;
    void visit(RenderObject object) {
      if (object is _ClippingViewport || object is NativeMeasurementRootMarker)
        return;
      if (object is RenderAbstractViewport) {
        if (object is RenderViewportBase) {
          if (identical(object.offset, position)) actual ??= object;
        } else {
          final recorded = _nativeBridge?.viewportLayout(object);
          if (recorded == null || identical(recorded.position, position)) {
            actual ??= object;
          }
        }
        return;
      }
      object.visitChildren(visit);
    }

    visit(ownerRender);
    return actual;
  }

  void recordNativeLayout() {
    ensureNativeBinding();
    final binding = nativeBinding;
    if (binding == null) return;
    final actual = findActualViewport();
    if (!identical(_nativeViewport, actual) && _nativeViewport != null) {
      _nativeBridge!.forgetViewportLayout(_nativeViewport!, binding);
    }
    _nativeViewport = actual;
    final position = binding.position;
    if (actual != null && position != null && position.hasPixels) {
      _nativeBridge!.recordViewportLayout(
        viewport: actual,
        binding: binding,
        logicalOffset: position.pixels,
        density: density,
      );
    }
  }

  void releaseNativeBinding() {
    final binding = nativeBinding;
    if (_nativeViewport != null && binding != null) {
      _nativeBridge!.forgetViewportLayout(_nativeViewport!, binding);
    }
    final owner = _nativeOwner;
    if (owner != null) {
      _nativeBridge!.releaseScrollBinding(owner: owner, mountLease: this);
    }
    _nativeViewport = null;
    _nativeOwner = null;
    nativeBinding = null;
    _nativeBridge = null;
  }

  void dispose() {
    releaseNativeBinding();
    _scrollClippingBindings.remove(this);
    if (controller is NativeClippingScrollController &&
        (controller as NativeClippingScrollController)._binding == this) {
      (controller as NativeClippingScrollController)._binding = null;
    }
  }

  void commit() {
    ensureNativeBinding();
    if (nativeBinding != null) return;
    if (!viewport.hasSize ||
        !controller.hasClients ||
        !controller.position.hasContentDimensions)
      return;
    final liveCells = <ViewClippingCellRenderBox>[];
    _ClippingContent? contentBox;
    RenderAbstractViewport? renderViewport;
    void visit(RenderObject object) {
      if (object is _ClippingViewport && !identical(object, viewport)) return;
      if (object is _ClippingContent) contentBox = object;
      if (object is RenderAbstractViewport) renderViewport ??= object;
      if (object is ViewClippingCellRenderBox) {
        liveCells.add(object);
        return;
      }
      object.visitChildren(visit);
    }

    viewport.visitChildren(visit);
    final offset = controller.offset;
    NativeClipRect rectOf(RenderBox box, {double scrollOffset = 0}) {
      final origin = MatrixUtils.transformPoint(
        box.getTransformTo(viewport),
        Offset.zero,
      );
      return NativeClipRect(
        pixel(origin.dx),
        pixel(origin.dy + scrollOffset),
        pixel(origin.dx + box.size.width),
        pixel(origin.dy + scrollOffset + box.size.height),
      );
    }

    RenderObject? parent = viewport.parent;
    while (parent != null &&
        parent is! _ClippingViewport &&
        parent is! NativeMeasurementRootMarker) {
      parent = parent.parent;
    }
    var bounds = NativeClipRect(
      0,
      0,
      pixel(viewport.size.width),
      pixel(viewport.size.height),
    );
    var parentClip = bounds;
    var parentEnabled = false;
    if (parent is _ClippingViewport && parent.hasSize) {
      final origin = MatrixUtils.transformPoint(
        viewport.getTransformTo(parent),
        Offset.zero,
      );
      bounds = NativeClipRect(
        pixel(origin.dx),
        pixel(origin.dy),
        pixel(origin.dx + viewport.size.width),
        pixel(origin.dy + viewport.size.height),
      );
      final clip = parent.measurementClip(density);
      parentClip = NativeClipRect(
        clip.left.toInt(),
        clip.top.toInt(),
        clip.right.toInt(),
        clip.bottom.toInt(),
      );
      parentEnabled = parent.enabled;
    }
    ancestor.scrollX = parentClip.left;
    ancestor.scrollY = parentClip.top;
    ancestor.layout(NativeClipRect(0, 0, parentClip.width, parentClip.height));
    final parentChanged =
        _ancestorClip != parentClip || _ancestorEnabled != parentEnabled;
    if (ancestor.enabled != parentEnabled) ancestor.setClipping(parentEnabled);
    final ancestorScrolled =
        _ancestorOffset != null && ancestorPosition?.pixels != _ancestorOffset;
    _ancestorOffset = ancestorPosition?.pixels;
    _ancestorClip = parentClip;
    _ancestorEnabled = parentEnabled;

    final contentEnabled = contentBox?.enabled ?? true;
    if (initialized) {
      if (scroll.enabled != viewport.enabled)
        scroll.setClipping(viewport.enabled);
      if (content.enabled != contentEnabled)
        content.setClipping(contentEnabled);
    }
    scroll.layout(bounds);
    NativeClipRect contentBounds;
    if (contentBox case final box? when box.hasSize) {
      contentBounds = rectOf(box, scrollOffset: offset);
    } else {
      var height = 0.0;
      renderViewport?.visitChildren((child) {
        if (child is RenderSliver) height += child.geometry?.scrollExtent ?? 0;
        if (child is RenderBox && child.hasSize) height = child.size.height;
      });
      contentBounds = NativeClipRect(
        0,
        0,
        pixel(viewport.size.width),
        pixel(height),
      );
    }
    content.layout(contentBounds);
    for (final cell in cells.keys.toList()) {
      if (!liveCells.contains(cell)) content.removeChild(cells.remove(cell)!);
    }
    for (final cell in liveCells) {
      if (!cell.hasSize) continue;
      final node = cells.putIfAbsent(cell, () {
        final node = NativeClippingNode(nowMilliseconds: _now);
        node.bounds = rectOf(
          cell,
          scrollOffset: offset,
        ).offset(-contentBounds.left, -contentBounds.top);
        content.addChild(node);
        return node;
      });
      node.animationActive = cell.layoutAnimationActive;
      node.layout(
        rectOf(
          cell,
          scrollOffset: offset,
        ).offset(-contentBounds.left, -contentBounds.top),
      );
    }
    if (!initialized) {
      content.setClipping(contentEnabled);
      scroll.setClipping(viewport.enabled);
      initialized = true;
    }
    if (scroll.scrollY != pixel(offset)) scroll.scrollTo(0, pixel(offset));
    if (parentEnabled && (parentChanged || ancestorScrolled))
      ancestor.updateClipping();
  }
}
