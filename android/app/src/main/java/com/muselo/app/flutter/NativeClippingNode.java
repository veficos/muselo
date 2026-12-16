/* Clipping attachment semantics from RN 0.73.11 ReactViewGroup,
 * ReactClippingViewGroupHelper and ReactScrollView (Meta Platforms, MIT).
 * Full license: docs/licenses/react-native.txt. */
package com.muselo.app.flutter;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.function.Consumer;

/** UI-owned clipping graph. Reading attachment never refreshes its cached clip. */
public final class NativeClippingNode {
  public enum Kind { ROOT, VIEW, SCROLL }

  /**
   * The scroll owner owns the single OnScrollDispatchHelper. It synchronously
   * runs accepted only when that helper accepts this notification, then emits
   * the scroll event. This graph neither filters nor produces native events.
   */
  public interface ScrollChange {
    void onScrollChanged(int x, int y, Runnable accepted);
  }

  public static final class Rect {
    public static final Rect EMPTY = new Rect(0, 0, 0, 0);
    public final int left, top, right, bottom;

    public Rect(int left, int top, int right, int bottom) {
      this.left = left; this.top = top; this.right = right; this.bottom = bottom;
    }

    public int width() { return right - left; }
    public int height() { return bottom - top; }
    public int[] values() { return new int[]{left, top, right, bottom}; }
    public boolean intersects(Rect other) {
      return left < other.right && other.left < right
          && top < other.bottom && other.top < bottom;
    }
    public Rect intersection(Rect other) {
      if (!intersects(other)) return EMPTY;
      return new Rect(Math.max(left, other.left), Math.max(top, other.top),
          Math.min(right, other.right), Math.min(bottom, other.bottom));
    }
    public Rect offset(int x, int y) {
      return new Rect(left + x, top + y, right + x, bottom + y);
    }
    @Override public boolean equals(Object value) {
      if (!(value instanceof Rect)) return false;
      Rect other = (Rect) value;
      return left == other.left && top == other.top
          && right == other.right && bottom == other.bottom;
    }
    @Override public int hashCode() {
      return ((left * 31 + top) * 31 + right) * 31 + bottom;
    }
  }

  public final Kind kind;
  public NativeClippingNode parent;
  public Rect bounds = Rect.EMPTY;
  public Rect clippingRect;
  public boolean enabled, animationActive;
  public int translationX, translationY, scrollX, scrollY;
  private final ScrollChange scrollChange;
  private final Consumer<String> onEvent;
  private final List<NativeClippingNode> children = new ArrayList<>();
  private List<NativeClippingNode> tracked;
  private final Set<NativeClippingNode> layoutListeners = new LinkedHashSet<>();
  private Integer pendingX, pendingY;

  /** onEvent is an optional layout/accepted-scroll observer, not an emitter. */
  public NativeClippingNode(Kind kind, ScrollChange scrollChange, Consumer<String> onEvent) {
    if (kind == null) throw new NullPointerException("Clipping kind");
    if (kind == Kind.SCROLL && scrollChange == null) {
      throw new NullPointerException("Scroll notification owner");
    }
    this.kind = kind; this.scrollChange = scrollChange; this.onEvent = onEvent;
  }

  public List<NativeClippingNode> attachedChildren() {
    List<NativeClippingNode> attached = new ArrayList<>();
    for (NativeClippingNode child : children) {
      if (child.parent == this) attached.add(child);
    }
    return attached;
  }
  private NativeClippingNode content() {
    for (NativeClippingNode child : children) {
      if (child.parent == this) return child;
    }
    return null;
  }
  private boolean contentReady() {
    NativeClippingNode content = content();
    return content != null && content.bounds.width() != 0 && content.bounds.height() != 0;
  }
  public boolean hasRoot() {
    for (NativeClippingNode node = this; node != null; node = node.parent) {
      if (node.kind == Kind.ROOT) return true;
    }
    return false;
  }

  public void addChild(NativeClippingNode child) {
    assert child.parent == null;
    children.add(child);
    child.parent = this;
    if (kind == Kind.VIEW && enabled) {
      tracked.add(child);
      child.layoutListeners.add(this);
      updateChild(child, clippingRect);
    } else if (kind == Kind.SCROLL) {
      child.layoutListeners.add(this);
    }
  }
  public void removeChild(NativeClippingNode child) {
    children.remove(child);
    if (tracked != null) tracked.remove(child);
    child.layoutListeners.remove(this);
    if (child.parent == this) child.parent = null;
  }

  private Rect drawingRect() {
    return new Rect(scrollX, scrollY, scrollX + bounds.width(), scrollY + bounds.height());
  }
  private Rect calculateClip() {
    if (parent == null) return Rect.EMPTY;
    if (parent.enabled) {
      Rect translated = bounds.offset(0, translationY);
      if (!parent.clippingRect.intersects(translated)) return Rect.EMPTY;
      return parent.clippingRect.intersection(translated).offset(
          -bounds.left - translationX + scrollX,
          -bounds.top - translationY + scrollY);
    }
    return drawingRect();
  }

  public void setClipping(boolean value) {
    if (kind == Kind.SCROLL) {
      if (value && clippingRect == null) clippingRect = Rect.EMPTY;
      enabled = value;
      updateClipping();
      return;
    }
    if (enabled == value) return;
    enabled = value;
    if (value) {
      clippingRect = calculateClip();
      tracked = attachedChildren();
      for (NativeClippingNode child : tracked) child.layoutListeners.add(this);
      updateClipping();
    } else {
      for (NativeClippingNode child : tracked) child.layoutListeners.remove(this);
      clippingRect = drawingRect();
      updateChildren(clippingRect);
      tracked = null;
      clippingRect = null;
    }
  }
  public void updateClipping() {
    if (!enabled) return;
    clippingRect = calculateClip();
    if (kind == Kind.SCROLL) {
      NativeClippingNode content = content();
      if (content != null) content.updateClipping();
    } else {
      updateChildren(clippingRect);
    }
  }
  private void updateChildren(Rect rect) {
    if (tracked == null) return;
    for (NativeClippingNode child : tracked) updateChild(child, rect);
  }
  private void updateChild(NativeClippingNode child, Rect rect) {
    boolean intersects = rect.intersects(child.bounds);
    boolean recursive = false;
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

  public void layout(Rect value, boolean force) {
    Rect old = bounds;
    bounds = value;
    if (old.width() != value.width() || old.height() != value.height()) {
      if (enabled) updateClipping();
    }
    boolean changed = !old.equals(value);
    if ((changed || force) && kind == Kind.SCROLL) {
      if (contentReady()) {
        scrollTo(pendingX == null ? scrollX : pendingX, pendingY == null ? scrollY : pendingY);
      }
      if (onEvent != null) onEvent.accept("layout");
    }
    if (changed) {
      for (NativeClippingNode listener : new ArrayList<>(layoutListeners)) {
        listener.childLayoutChanged(this);
      }
    }
  }
  private void childLayoutChanged(NativeClippingNode child) {
    if (kind == Kind.SCROLL) {
      if (hasRoot() && contentReady()) {
        int maxY = Math.max(0, content().bounds.height() - bounds.height());
        if (scrollY > maxY) scrollTo(scrollX, maxY);
      }
    } else if (enabled && parent != null) {
      boolean intersects = clippingRect.intersects(child.bounds);
      if (intersects != (child.parent != null) && tracked.contains(child)) {
        updateChild(child, clippingRect);
      }
    }
  }
  public void attachedToWindow() {
    if (enabled) updateClipping();
  }
  private static int clamp(int value, int viewport, int child) {
    return viewport >= child || value < 0 ? 0
        : viewport + value > child ? child - viewport : value;
  }
  public void scrollTo(int x, int y) {
    assert kind == Kind.SCROLL;
    NativeClippingNode content = content();
    if (content != null) {
      int nextX = clamp(x, bounds.width(), content.bounds.width());
      int nextY = clamp(y, bounds.height(), content.bounds.height());
      if (nextX != scrollX || nextY != scrollY) {
        scrollX = nextX; scrollY = nextY;
        notifyScroll();
      }
    }
    boolean ready = contentReady();
    pendingX = ready ? null : x;
    pendingY = ready ? null : y;
  }
  public void notifyScroll() {
    scrollChange.onScrollChanged(scrollX, scrollY, () -> {
      if (enabled) updateClipping();
      if (onEvent != null) onEvent.accept("SCROLL");
    });
  }
}
