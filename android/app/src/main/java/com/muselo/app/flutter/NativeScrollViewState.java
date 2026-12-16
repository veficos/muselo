/* Scroll command/state semantics from RN 0.73.11 ReactScrollViewManager,
 * ReactScrollViewCommandHelper and ReactScrollView (Meta Platforms, MIT).
 * Full license: docs/licenses/react-native.txt. */
package com.muselo.app.flutter;

import android.content.Context;
import com.facebook.react.bridge.RetryableMountingLayerException;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;

/**
 * One UI-owned scroll instance. The event owner supplies the
 * single duplicate filter; the clipping node owns offsets and attachment.
 * This owner currently models the zero-padding content/viewport boundary.
 */
public final class NativeScrollViewState {
  public final int target;
  public final long generation, viewId;
  public final NativeClippingNode node;
  public final NativeScrollEventState events;
  private final Consumer<NativeScrollViewState> changed;
  private final NativeScrollAnimation animation;
  private long smoothRequestId;
  private boolean disposed;
  private int throttle = 50;
  private boolean hasDispatcher = true;
  private boolean activelyScrolling;
  private boolean offsetTouched, initialized;
  private boolean initializationDeferred;
  private double initialLogicalX, initialLogicalY;
  private float initialDensity;
  private long revision, requestId, consumedInputSequence;
  private int publishedX, publishedY;
  private volatile Map<String, Object> published;

  public NativeScrollViewState(int target, long generation, long viewId,
      NativeScrollEventState events, Consumer<NativeScrollViewState> changed) {
    this(target, generation, viewId, events, changed, null);
  }

  public NativeScrollViewState(int target, long generation, long viewId,
      NativeScrollEventState events, Consumer<NativeScrollViewState> changed, Context context) {
    if (events == null) throw new NullPointerException("Scroll event owner");
    if (changed == null) throw new NullPointerException("Scroll state observer");
    this.target = target; this.generation = generation; this.viewId = viewId;
    this.events = events; this.changed = changed;
    node = new NativeClippingNode(NativeClippingNode.Kind.SCROLL, this::scrollChanged, null);
    animation = context == null ? null : new NativeScrollAnimation(context, this);
    publish();
  }

  /** Props do not constitute a scroll notification. Called by the UI owner. */
  public void configure(int throttle, boolean dispatcher) {
    this.throttle = throttle;
    hasDispatcher = dispatcher;
  }

  private void scrollChanged(int x, int y, Runnable accepted) {
    activelyScrolling = true;
    synchronized (events) {
      configureEvents(x, y);
      events.notifyScroll(accepted);
    }
    boolean moved = node.scrollX != publishedX || node.scrollY != publishedY;
    if (moved) revision++;
    publish();
    if (moved) changed.accept(this);
  }

  /** Read the UI graph's installed metrics, never a later Dart layout sample. */
  private void configureEvents(int x, int y) {
    List<NativeClippingNode> children = node.attachedChildren();
    NativeClippingNode content = children.isEmpty() ? null : children.get(0);
    events.configure(new int[]{x, y,
          content == null ? 0 : content.bounds.width(),
          content == null ? 0 : content.bounds.height(),
          node.bounds.width(), node.bounds.height()},
          throttle, content != null, hasDispatcher);
  }

  /**
   * An already observed physical change enters the same UI owner as commands.
   * It is not a scrollTo request: Android's onOverScrolled can expose offsets
   * outside content bounds and does not rewrite pending command offsets.
   */
  public void input(String name, int x, int y, float velocityX, float velocityY,
                    boolean notifySameOffset) {
    input(name, x, y, velocityX, velocityY, notifySameOffset, 0, true);
  }

  public void input(String name, int x, int y, float velocityX, float velocityY,
                    boolean notifySameOffset, long inputSequence, boolean updatePosition) {
    if (disposed) return;
    if (inputSequence < 0) throw new IllegalArgumentException("Scroll input sequence");
    if (inputSequence > 0 && inputSequence <= consumedInputSequence) {
      changed.accept(this);
      return;
    }
    if (inputSequence > 0) consumedInputSequence = inputSequence;
    long before = revision;
    if (name == null) {
      boolean moved = updatePosition && (x != node.scrollX || y != node.scrollY);
      if (updatePosition) {
        offsetTouched = true;
        node.scrollX = x; node.scrollY = y;
      }
      if (moved || notifySameOffset) node.notifyScroll();
    } else {
      synchronized (events) {
        configureEvents(node.scrollX, node.scrollY);
        events.emit(name, velocityX, velocityY);
        if ("topScrollBeginDrag".equals(name) && animation != null) animation.beginDrag();
      }
    }
    if (inputSequence > 0 && revision == before) {
      revision++;
      publish();
      changed.accept(this);
    }
  }

  /** Once-only initial layout offset; earlier user input/commands take priority. */
  public void initialize(double logicalX, double logicalY, float density) {
    initialize(logicalX, logicalY, density, false);
  }

  public void initialize(double logicalX, double logicalY, float density, boolean defer) {
    if (initialized || initializationDeferred) return;
    if (defer) {
      initializationDeferred = true;
      initialLogicalX = logicalX; initialLogicalY = logicalY; initialDensity = density;
      return;
    }
    initialized = true;
    long before = revision;
    if (!offsetTouched) {
      node.scrollTo(Math.round((float) logicalX * density),
          Math.round((float) logicalY * density));
    }
    if (revision == before) {
      revision++;
      publish();
      changed.accept(this);
    }
  }

  /** Completes only the initialization owned by this instance, after its inputs. */
  public void finishInputBatch() {
    if (!initializationDeferred) return;
    initializationDeferred = false;
    initialize(initialLogicalX, initialLogicalY, initialDensity);
  }

  /** Decode command arguments when the queued UI command actually executes. */
  public void command(Object id, List<?> args, float density, long requestId) {
    if (args == null) throw new AssertionError();
    if (id == null) throw new NullPointerException("Scroll command");
    boolean scrollTo = id instanceof Number
        ? ((Number) id).intValue() == 1 : "scrollTo".equals(id);
    boolean scrollToEnd = id instanceof Number
        ? ((Number) id).intValue() == 2 : "scrollToEnd".equals(id);
    final int x, y;
    final boolean animated;
    if (scrollTo) {
      x = Math.round((float) ((Number) args.get(0)).doubleValue() * density);
      y = Math.round((float) ((Number) args.get(1)).doubleValue() * density);
      animated = (Boolean) args.get(2);
    } else if (scrollToEnd) {
      animated = (Boolean) args.get(0);
      List<NativeClippingNode> children = node.attachedChildren();
      if (children.isEmpty()) {
        throw new RetryableMountingLayerException("scrollToEnd called on ScrollView without child");
      }
      x = node.scrollX;
      y = children.get(0).bounds.height();
    } else {
      Object command = id instanceof Number ? ((Number) id).intValue() : id;
      throw new IllegalArgumentException(
          "Unsupported command " + command + " received by ReactScrollViewManager.");
    }
    if (disposed) return;
    if (animated && animation == null) {
      throw new IllegalStateException("Animated scroll owner requires an Android context");
    }
    offsetTouched = true;
    this.requestId = requestId;
    long before = revision;
    if (animated) {
      smoothRequestId = requestId;
      animation.smoothScrollTo(x, y);
    } else {
      node.scrollTo(x, y);
    }
    if (revision == before) {
      revision++;
      publish();
      changed.accept(this);
    }
  }

  void animationChanged() {
    if (disposed) return;
    revision++;
    publish();
    changed.accept(this);
  }

  public void dispose() {
    if (disposed) return;
    disposed = true;
    if (animation != null) animation.dispose();
  }

  private void publish() {
    Map<String, Object> value = new LinkedHashMap<>();
    value.put("target", target);
    value.put("generation", generation);
    value.put("view", viewId);
    value.put("revision", revision);
    value.put("x", node.scrollX);
    value.put("y", node.scrollY);
    value.put("activelyScrolling", activelyScrolling);
    value.put("initialized", initialized);
    value.put("offsetEstablished", initialized || offsetTouched);
    value.put("requestId", requestId);
    value.put("smoothRequestId", smoothRequestId);
    value.put("animationRunning", animation != null && animation.running());
    value.put("animationGeneration", animation == null ? 0L : animation.generation());
    value.put("animationTerminalReason", animation == null ? "idle" : animation.terminalReason());
    value.put("consumedInputSequence", consumedInputSequence);
    publishedX = node.scrollX; publishedY = node.scrollY;
    published = Collections.unmodifiableMap(value);
  }

  /** Cross-thread reads observe one completed publication, never a live node. */
  public Map<String, Object> snapshot() { return new LinkedHashMap<>(published); }

  public int[] offset() {
    Map<String, Object> value = published;
    return new int[]{((Number) value.get("x")).intValue(), ((Number) value.get("y")).intValue()};
  }
}
