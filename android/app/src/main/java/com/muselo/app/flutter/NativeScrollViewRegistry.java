package com.muselo.app.flutter;

import android.content.Context;
import com.facebook.react.bridge.RetryableMountingLayerException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Consumer;
import java.util.function.LongFunction;

/** Engine-scoped graph; mutations execute exclusively in the native UI queue. */
public final class NativeScrollViewRegistry implements NativeViewOperations.Environment {
  public interface Events {
    NativeScrollEventState create(int target, long generation, long viewId);
    default void drop(int target, long generation) {}
    default boolean hasPendingPhysicalInput(int target, long generation) { return false; }
  }
  private final Context context;
  private final Events events;
  private final Consumer<NativeScrollViewState> changed;
  private final LongFunction<Float> density;
  private final Map<Long, NativeClippingNode> nodes = new HashMap<>();
  private final Map<Integer, NativeScrollViewState> scrolls = new HashMap<>();
  private final Map<Long, Integer> scrollTargets = new HashMap<>();
  private final Map<Long, Long> parents = new HashMap<>();
  private final Map<Long, Set<Long>> children = new HashMap<>();
  private boolean closed;

  public NativeScrollViewRegistry(Events events, Consumer<NativeScrollViewState> changed,
                                  LongFunction<Float> density) {
    this(events, changed, density, null);
  }

  public NativeScrollViewRegistry(Events events, Consumer<NativeScrollViewState> changed,
                                  LongFunction<Float> density, Context context) {
    this.context = context;
    this.events = events; this.changed = changed; this.density = density;
  }

  /** Return a captured create, never mount a view on the JNI caller thread. */
  public Runnable create(long nodeId, int kind, int target, long generation, long viewId) {
    if (kind < 0 || kind >= NativeClippingNode.Kind.values().length) {
      throw new IllegalArgumentException("Clipping node kind");
    }
    NativeClippingNode.Kind type = NativeClippingNode.Kind.values()[kind];
    return () -> {
      synchronized (this) {
        if (closed) return;
        if (nodes.containsKey(nodeId)) throw new IllegalStateException("Duplicate clipping node " + nodeId);
        NativeClippingNode node;
        if (type == NativeClippingNode.Kind.SCROLL) {
          if (scrolls.containsKey(target)) throw new IllegalStateException("Duplicate scroll target " + target);
          NativeScrollViewState state = new NativeScrollViewState(target, generation, viewId,
              events.create(target, generation, viewId), changed, context);
          scrolls.put(target, state); scrollTargets.put(nodeId, target); node = state.node;
        } else node = new NativeClippingNode(type, null, null);
        nodes.put(nodeId, node); children.put(nodeId, new LinkedHashSet<>());
      }
    };
  }

  public synchronized NativeClippingNode node(long nodeId) {
    NativeClippingNode node = nodes.get(nodeId);
    if (node == null) throw new IllegalStateException("Unknown clipping node " + nodeId);
    return node;
  }

  public synchronized NativeScrollViewState state(int target, long generation) {
    NativeScrollViewState state = scrolls.get(target);
    if (state == null || state.generation != generation) {
      throw new RetryableMountingLayerException("Trying to resolve view with tag " + target + " which doesn't exist");
    }
    return state;
  }

  public synchronized void command(int target, long generation, Object id, List<?> args, long requestId) {
    if (closed) return;
    NativeScrollViewState current = scrolls.get(target);
    if (current == null || current.generation != generation) {
      throw new RetryableMountingLayerException("Trying to send command to a non-existing view with tag ["
          + target + "] and command " + id);
    }
    NativeScrollViewState state = state(target, generation);
    state.command(id, args, density.apply(state.viewId), requestId);
  }

  /** Real input is already an observed position, not a retryable view command. */
  public synchronized boolean input(int target, long generation, String name,
      int x, int y, float velocityX, float velocityY, boolean notifySameOffset) {
    return input(target, generation, name, x, y, velocityX, velocityY, notifySameOffset, 0, true);
  }

  public synchronized boolean input(int target, long generation, String name,
      int x, int y, float velocityX, float velocityY, boolean notifySameOffset,
      long inputSequence, boolean updatePosition) {
    NativeScrollViewState state = scrolls.get(target);
    if (closed || state == null || state.generation != generation) return false;
    state.input(name, x, y, velocityX, velocityY, notifySameOffset, inputSequence, updatePosition);
    return true;
  }

  public synchronized void finishInputBatch(int target, long generation) {
    NativeScrollViewState state = scrolls.get(target);
    if (!closed && state != null && state.generation == generation) state.finishInputBatch();
  }

  @Override public synchronized int[] offset(int target, long generation) {
    NativeScrollViewState state = scrolls.get(target);
    return closed || state == null || state.generation != generation ? null : state.offset();
  }

  @Override public synchronized boolean hasRoot(long nodeId) {
    NativeClippingNode node = nodes.get(nodeId);
    return !closed && node != null && node.hasRoot();
  }

  public synchronized Map<String, Object> snapshot(int target, long generation) {
    NativeScrollViewState state = scrolls.get(target);
    return closed || state == null || state.generation != generation ? null : state.snapshot();
  }

  private static long integer(List<?> op, int index) { return ((Number) op.get(index)).longValue(); }
  private static int pixel(List<?> op, int index) { return ((Number) op.get(index)).intValue(); }
  private static void length(List<?> op, int expected) {
    if (op.size() != expected) throw new IllegalArgumentException("Clipping operation fields");
  }

  /** Decode all fields now, own primitives, and defer lookup/mutation until UI. */
  @Override public Runnable decode(List<?> op) {
    int kind = pixel(op, 0); long id = integer(op, 1);
    final Runnable action;
    switch (kind) {
      case 10: case 11: {
        length(op, 3); long child = integer(op, 2);
        action = kind == 10 ? () -> add(id, child) : () -> remove(id, child); break;
      }
      case 12: {
        length(op, 7);
        NativeClippingNode.Rect bounds = new NativeClippingNode.Rect(
            pixel(op, 2), pixel(op, 3), pixel(op, 4), pixel(op, 5));
        boolean force = (Boolean) op.get(6);
        action = () -> node(id).layout(bounds, force); break;
      }
      case 13: {
        length(op, 3); boolean enabled = (Boolean) op.get(2);
        action = () -> node(id).setClipping(enabled); break;
      }
      case 14: {
        length(op, 5); int x = pixel(op, 2), y = pixel(op, 3); boolean animation = (Boolean) op.get(4);
        action = () -> { NativeClippingNode node = node(id);
          node.translationX = x; node.translationY = y; node.animationActive = animation; }; break;
      }
      case 15: {
        length(op, 4); int throttle = pixel(op, 2); boolean dispatcher = (Boolean) op.get(3);
        action = () -> {
          Integer target = scrollTargets.get(id);
          if (target == null) throw new IllegalArgumentException("Node is not a scroll view " + id);
          scrolls.get(target).configure(throttle, dispatcher);
        }; break;
      }
      case 16: length(op, 2); action = () -> drop(id); break;
      case 19: {
        length(op, 4);
        double x = ((Number) op.get(2)).doubleValue(), y = ((Number) op.get(3)).doubleValue();
        action = () -> {
          Integer target = scrollTargets.get(id);
          if (target == null) throw new IllegalArgumentException("Node is not a scroll view " + id);
          NativeScrollViewState state = scrolls.get(target);
          state.initialize(x, y, density.apply(state.viewId),
              events.hasPendingPhysicalInput(target, state.generation));
        }; break;
      }
      default: throw new IllegalArgumentException("Unknown clipping operation " + kind);
    }
    return () -> { synchronized (this) { if (!closed) action.run(); } };
  }

  private void add(long parent, long child) {
    NativeClippingNode a = node(parent), b = node(child);
    if (parents.containsKey(child)) throw new IllegalStateException("Child already has a logical parent " + child);
    for (Long cursor = parent; cursor != null; cursor = parents.get(cursor)) {
      if (cursor == child) throw new IllegalArgumentException("Clipping parent cycle");
    }
    a.addChild(b); parents.put(child, parent); children.get(parent).add(child);
    if (b.hasRoot()) dispatchAttachedToWindow(b);
  }

  private void dispatchAttachedToWindow(NativeClippingNode node) {
    node.attachedToWindow();
    for (NativeClippingNode child : node.attachedChildren()) {
      dispatchAttachedToWindow(child);
    }
  }

  private void remove(long parent, long child) {
    NativeClippingNode a = node(parent), b = node(child);
    if (!Long.valueOf(parent).equals(parents.get(child))) {
      throw new IllegalStateException("Different logical clipping parent");
    }
    a.removeChild(b); parents.remove(child); children.get(parent).remove(child);
  }

  private void drop(long id) {
    if (!nodes.containsKey(id)) return;
    for (long child : new ArrayList<>(children.get(id))) drop(child);
    Long parent = parents.get(id);
    if (parent != null) remove(parent, id);
    Integer target = scrollTargets.remove(id);
    if (target != null) {
      NativeScrollViewState state = scrolls.remove(target);
      state.dispose();
      events.drop(target, state.generation);
    }
    children.remove(id); nodes.remove(id);
  }

  public synchronized void close() {
    closed = true;
    for (NativeScrollViewState state : scrolls.values()) state.dispose();
    nodes.clear(); scrolls.clear(); scrollTargets.clear(); parents.clear(); children.clear();
  }
}
