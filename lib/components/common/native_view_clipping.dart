enum NativeClippingKind { root, view, scroll }

class NativeClipRect {
  final int left, top, right, bottom;
  const NativeClipRect(this.left, this.top, this.right, this.bottom);
  static const empty = NativeClipRect(0, 0, 0, 0);
  int get width => right - left;
  int get height => bottom - top;
  bool intersects(NativeClipRect other) =>
      left < other.right &&
      other.left < right &&
      top < other.bottom &&
      other.top < bottom;
  NativeClipRect intersection(NativeClipRect other) => !intersects(other)
      ? empty
      : NativeClipRect(
          left > other.left ? left : other.left,
          top > other.top ? top : other.top,
          right < other.right ? right : other.right,
          bottom < other.bottom ? bottom : other.bottom,
        );
  NativeClipRect offset(int x, int y) =>
      NativeClipRect(left + x, top + y, right + x, bottom + y);
  List<int> get values => [left, top, right, bottom];
  @override
  bool operator ==(Object other) =>
      other is NativeClipRect &&
      left == other.left &&
      top == other.top &&
      right == other.right &&
      bottom == other.bottom;
  @override
  int get hashCode => Object.hash(left, top, right, bottom);
}

/// Tracks native parent attachment independently of retained Flutter elements.
/// Reading [parent] or [clippingRect] never updates clipping or layout.
class NativeClippingNode {
  final NativeClippingKind kind;
  final int Function() nowMilliseconds;
  final void Function(String event)? onEvent;
  NativeClippingNode? parent;
  final _children = <NativeClippingNode>[];
  List<NativeClippingNode>? _tracked;
  final _layoutListeners = <NativeClippingNode>{};
  NativeClipRect bounds = NativeClipRect.empty;
  NativeClipRect? clippingRect;
  bool enabled = false;
  bool animationActive = false;
  int translationX = 0, translationY = 0;
  int scrollX = 0, scrollY = 0;
  int? _pendingX, _pendingY;
  int _lastScrollTime = -11;
  int _previousScrollX = -2147483648, _previousScrollY = -2147483648;

  NativeClippingNode({
    this.kind = NativeClippingKind.view,
    required this.nowMilliseconds,
    this.onEvent,
  });

  List<NativeClippingNode> get attachedChildren =>
      _children.where((child) => identical(child.parent, this)).toList();
  NativeClippingNode? get _content => attachedChildren.firstOrNull;
  bool get _contentReady =>
      _content != null &&
      _content!.bounds.width != 0 &&
      _content!.bounds.height != 0;
  bool get hasRoot {
    NativeClippingNode? node = this;
    while (node != null) {
      if (node.kind == NativeClippingKind.root) return true;
      node = node.parent;
    }
    return false;
  }

  void addChild(NativeClippingNode child) {
    assert(child.parent == null);
    _children.add(child);
    child.parent = this;
    if (kind == NativeClippingKind.view && enabled) {
      _tracked!.add(child);
      child._layoutListeners.add(this);
      _updateChild(child, clippingRect!);
    } else if (kind == NativeClippingKind.scroll) {
      child._layoutListeners.add(this);
    }
  }

  void removeChild(NativeClippingNode child) {
    _children.remove(child);
    _tracked?.remove(child);
    child._layoutListeners.remove(this);
    if (identical(child.parent, this)) child.parent = null;
  }

  NativeClipRect get _drawingRect => NativeClipRect(
    scrollX,
    scrollY,
    scrollX + bounds.width,
    scrollY + bounds.height,
  );

  NativeClipRect _calculateClip() {
    final ancestor = parent;
    if (ancestor == null) return NativeClipRect.empty;
    if (ancestor.enabled) {
      final rect = ancestor.clippingRect!;
      final translated = bounds.offset(0, translationY);
      if (!rect.intersects(translated)) return NativeClipRect.empty;
      return rect
          .intersection(translated)
          .offset(
            -bounds.left - translationX + scrollX,
            -bounds.top - translationY + scrollY,
          );
    }
    return _drawingRect;
  }

  void setClipping(bool value) {
    if (kind == NativeClippingKind.scroll) {
      if (value) clippingRect ??= NativeClipRect.empty;
      enabled = value;
      updateClipping();
      return;
    }
    if (enabled == value) return;
    enabled = value;
    if (value) {
      clippingRect = _calculateClip();
      _tracked = attachedChildren;
      for (final child in _tracked!) {
        child._layoutListeners.add(this);
      }
      updateClipping();
    } else {
      for (final child in _tracked!) {
        child._layoutListeners.remove(this);
      }
      clippingRect = _drawingRect;
      _updateChildren(clippingRect!);
      _tracked = null;
      clippingRect = null;
    }
  }

  void updateClipping() {
    if (!enabled) return;
    clippingRect = _calculateClip();
    if (kind == NativeClippingKind.scroll) {
      _content?.updateClipping();
    } else {
      _updateChildren(clippingRect!);
    }
  }

  void _updateChildren(NativeClipRect rect) {
    for (final child in _tracked ?? const <NativeClippingNode>[]) {
      _updateChild(child, rect);
    }
  }

  void _updateChild(NativeClippingNode child, NativeClipRect rect) {
    final intersects = rect.intersects(child.bounds);
    var recursive = false;
    if (!intersects && child.parent != null && !child.animationActive) {
      child.parent = null;
      recursive = true;
    } else if (intersects && child.parent == null) {
      child.parent = this;
      recursive = true;
    } else if (intersects) {
      recursive = true;
    }
    if (recursive && child.enabled) child.updateClipping();
  }

  void layout(NativeClipRect value, {bool force = false}) {
    final old = bounds;
    bounds = value;
    if (old.width != value.width || old.height != value.height) {
      if (enabled) updateClipping();
    }
    if ((old != value || force) && kind == NativeClippingKind.scroll) {
      if (_contentReady) scrollTo(_pendingX ?? scrollX, _pendingY ?? scrollY);
      onEvent?.call('layout');
    }
    if (old != value) {
      for (final listener in _layoutListeners.toList()) {
        listener._childLayoutChanged(this);
      }
    }
  }

  void _childLayoutChanged(NativeClippingNode child) {
    if (kind == NativeClippingKind.scroll) {
      if (parent != null && _contentReady) {
        final maxY = _content!.bounds.height - bounds.height;
        if (scrollY > (maxY > 0 ? maxY : 0)) {
          scrollTo(scrollX, maxY > 0 ? maxY : 0);
        }
      }
    } else if (enabled && parent != null) {
      final intersects = clippingRect!.intersects(child.bounds);
      if (intersects != (child.parent != null) && _tracked!.contains(child)) {
        _updateChild(child, clippingRect!);
      }
    }
  }

  void scrollTo(int x, int y) {
    assert(kind == NativeClippingKind.scroll);
    final content = _content;
    if (content != null) {
      int clamp(int value, int viewport, int child) =>
          viewport >= child || value < 0
          ? 0
          : viewport + value > child
          ? child - viewport
          : value;
      final nextX = clamp(x, bounds.width, content.bounds.width);
      final nextY = clamp(y, bounds.height, content.bounds.height);
      if (nextX != scrollX || nextY != scrollY) {
        scrollX = nextX;
        scrollY = nextY;
        notifyScroll();
      }
    }
    _pendingX = _contentReady ? null : x;
    _pendingY = _contentReady ? null : y;
  }

  void notifyScroll() {
    final now = nowMilliseconds();
    final dispatch =
        now - _lastScrollTime > 10 ||
        _previousScrollX != scrollX ||
        _previousScrollY != scrollY;
    _lastScrollTime = now;
    _previousScrollX = scrollX;
    _previousScrollY = scrollY;
    if (dispatch) {
      if (enabled) updateClipping();
      onEvent?.call('SCROLL');
    }
  }
}
