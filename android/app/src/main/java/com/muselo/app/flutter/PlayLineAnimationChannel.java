package com.muselo.app.flutter;

import android.os.Handler;
import android.os.Looper;
import com.facebook.react.animated.PlayLineNativeDriver;
import com.facebook.react.bridge.LifecycleEventListener;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReadableMap;
import com.facebook.react.modules.core.ChoreographerCompat;
import com.facebook.react.modules.core.ReactChoreographer;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/** Engine-owned opacity driver. Values and completion are separate real messages. */
public final class PlayLineAnimationChannel implements LifecycleEventListener, AutoCloseable {
  public static final String NAME = "com.muselo.app/playLineAnimation";
  private final Handler ui = new Handler(Looper.getMainLooper());
  private final ReactApplicationContext context;
  private final MethodChannel channel;
  private final NativeRuntimeMessageQueue messages;
  private final boolean ownsMessages;
  private final Map<Integer, Node> nodes = new LinkedHashMap<>();
  /** UI-thread display endpoint, independent of Dart message delivery. */
  public interface OpacityTarget { void setOpacity(double value); }
  private static final class Display {
    final int epoch;
    final OpacityTarget target;
    Display(int epoch, OpacityTarget target) { this.epoch = epoch; this.target = target; }
  }
  private final Map<Integer, Display> displays = new LinkedHashMap<>();
  private final Map<Integer, Integer> latestEpochs = new LinkedHashMap<>();
  private final TreeMap<Integer, Integer> releasedOwners = new TreeMap<>();

  private boolean isReleased(int owner) {
    Map.Entry<Integer, Integer> range = releasedOwners.floorEntry(owner);
    return range != null && range.getValue() >= owner;
  }

  private void releaseOwner(int owner) {
    latestEpochs.remove(owner);
    Map.Entry<Integer, Integer> lower = releasedOwners.floorEntry(owner);
    if (lower != null && lower.getValue() >= owner) return;
    int first = owner, last = owner;
    if (lower != null && (long) lower.getValue() + 1 == owner) {
      first = lower.getKey();
      releasedOwners.remove(first);
    }
    Map.Entry<Integer, Integer> higher = releasedOwners.ceilingEntry(owner);
    if (higher != null && (long) owner + 1 == higher.getKey()) {
      last = higher.getValue();
      releasedOwners.remove(higher.getKey());
    }
    releasedOwners.put(first, last);
  }

  public void bindDisplay(int owner, int epoch, OpacityTarget target) {
    assertUi();
    if (closed) throw new IllegalStateException("Animation engine closed");
    if (isReleased(owner)) throw new IllegalStateException("Animation owner released");
    Display old = displays.get(owner);
    if (old != null && old.epoch >= epoch) throw new IllegalStateException("Duplicate or stale display epoch");
    Node n = nodes.get(owner);
    if (n != null && n.epoch > epoch) throw new IllegalStateException("Stale display epoch");
    if (n == null && latestEpochs.getOrDefault(owner, 0) >= epoch)
      throw new IllegalStateException("Detached display epoch");
    displays.put(owner, new Display(epoch, target));
    if (n != null && n.epoch == epoch) target.setOpacity(n.driver.value());
  }

  public void unbindDisplay(int owner, int epoch, OpacityTarget target) {
    assertUi();
    Display current = displays.get(owner);
    if (current != null && current.epoch == epoch && current.target == target) displays.remove(owner);
  }

  private void display(Node node) {
    Display target = displays.get(node.owner);
    if (target != null && target.epoch == node.epoch) target.target.setOpacity(node.driver.value());
  }
  private final ArrayDeque<Runnable> operations = new ArrayDeque<>();
  private boolean closed, resumed, framePosted, flushPosted;

  private static final class Node {
    final int owner, epoch;
    final PlayLineNativeDriver driver;
    Node(int owner, int epoch, double initial) {
      this.owner = owner; this.epoch = epoch; driver = new PlayLineNativeDriver(initial);
    }
  }

  private final Runnable flush = () -> {
    flushPosted = false;
    if (closed) return;
    while (!operations.isEmpty()) operations.removeFirst().run();
    scheduleFrame();
  };

  private final ChoreographerCompat.FrameCallback frame = new ChoreographerCompat.FrameCallback() {
    @Override public void doFrame(long nanos) {
      framePosted = false;
      if (closed || !resumed) return;
      try {
        for (Node node : new ArrayList<>(nodes.values())) {
          if (!node.driver.active()) continue;
          node.driver.frame(nanos);
          display(node);
          emit("value", Arrays.asList(node.owner, node.epoch, node.driver.value()));
          if (node.driver.finished()) complete(node, true);
        }
        scheduleFrame();
      } catch (RuntimeException failure) {
        context.getExceptionHandler().handleException(failure);
      }
    }
  };

  public PlayLineAnimationChannel(BinaryMessenger messenger, ReactApplicationContext context) {
    this(messenger, context, new NativeRuntimeMessageQueue(), true);
  }

  public PlayLineAnimationChannel(BinaryMessenger messenger, ReactApplicationContext context,
      NativeRuntimeMessageQueue messages) {
    this(messenger, context, messages, false);
  }

  private PlayLineAnimationChannel(BinaryMessenger messenger, ReactApplicationContext context,
      NativeRuntimeMessageQueue messages, boolean ownsMessages) {
    assertUi();
    this.context = context;
    this.messages = messages;
    this.ownsMessages = ownsMessages;
    channel = new MethodChannel(messenger, NAME);
    ReactChoreographer.initialize();
    channel.setMethodCallHandler(this::receive);
    context.addLifecycleEventListener(this);
  }

  private static void assertUi() {
    if (Looper.myLooper() != Looper.getMainLooper()) {
      throw new IllegalStateException("PlayLine animation requires the platform thread");
    }
  }

  private void emit(String method, List<Object> args) {
    final List<Object> payload = java.util.Collections.unmodifiableList(new ArrayList<>(args));
    if (!closed) messages.emit(() -> {
      if (!closed && context.hasActiveReactInstance()) channel.invokeMethod(method, payload);
    });
  }

  private void complete(Node node, boolean finished) {
    if (!node.driver.active()) return;
    int animation = node.driver.animationId();
    double value = node.driver.value();
    node.driver.stop();
    emit("end", Arrays.asList(node.owner, node.epoch, animation, finished, value));
  }

  private void scheduleFrame() {
    if (closed || !resumed || framePosted) return;
    boolean active = false;
    for (Node node : nodes.values()) active |= node.driver.active();
    if (!active) return;
    framePosted = true;
    ReactChoreographer.getInstance().postFrameCallback(
        ReactChoreographer.CallbackType.NATIVE_ANIMATED_MODULE, frame);
  }

  private Node node(int owner, int epoch) {
    Node node = nodes.get(owner);
    if (node == null || node.epoch != epoch) throw new IllegalStateException("Unknown animation node");
    return node;
  }

  private void receive(MethodCall call, MethodChannel.Result result) {
    assertUi();
    if (closed) { result.error("animation_closed", "Animation engine is closed", null); return; }
    if (!(call.arguments instanceof List)) {
      result.error("animation_arguments", "Ordered arguments required", null); return;
    }
    List<?> args = (List<?>) call.arguments;
    final Runnable operation;
    try {
      int owner = ((Number) args.get(0)).intValue();
      switch (call.method) {
        case "attach": {
          if (args.size() != 3) throw new IllegalArgumentException("attach arity");
          int epoch = ((Number) args.get(1)).intValue();
          double initial = ((Number) args.get(2)).doubleValue();
          operation = () -> {
            if (nodes.containsKey(owner)) throw new IllegalStateException("Duplicate animation owner");
            if (isReleased(owner) || latestEpochs.getOrDefault(owner, 0) >= epoch)
              throw new IllegalStateException("Stale animation owner epoch");
            latestEpochs.put(owner, epoch);
            Node n = new Node(owner, epoch, initial);
            nodes.put(owner, n);
            display(n);
          }; break;
        }
        case "start": {
          if (args.size() != 5) throw new IllegalArgumentException("start arity");
          int epoch = ((Number) args.get(1)).intValue();
          int animation = ((Number) args.get(2)).intValue();
          Map<String, Object> config = new LinkedHashMap<>();
          config.put("toValue", ((Number) args.get(3)).doubleValue());
          config.put("frames", new ArrayList<>((List<?>) args.get(4)));
          config.put("iterations", 1.0);
          ReadableMap nativeConfig = new ReadableMap(config);
          operation = () -> {
            Node n = node(owner, epoch);
            complete(n, false);
            n.driver.start(animation, nativeConfig);
          }; break;
        }
        case "stop": {
          if (args.size() != 3) throw new IllegalArgumentException("stop arity");
          int epoch = ((Number) args.get(1)).intValue();
          int animation = ((Number) args.get(2)).intValue();
          operation = () -> {
            Node n = node(owner, epoch);
            if (n.driver.active() && n.driver.animationId() == animation) complete(n, false);
          }; break;
        }
        case "detach": {
          if (args.size() != 2) throw new IllegalArgumentException("detach arity");
          int epoch = ((Number) args.get(1)).intValue();
          operation = () -> {
            Node n = node(owner, epoch);
            emit("snapshot", Arrays.asList(n.owner, n.epoch, n.driver.value()));
            complete(n, false);
            nodes.remove(owner);
            Display target = displays.get(owner);
            if (target != null && target.epoch == epoch) displays.remove(owner);
          }; break;
        }
        case "release": {
          if (args.size() != 1) throw new IllegalArgumentException("release arity");
          operation = () -> {
            releaseOwner(owner);
            Node n = nodes.remove(owner);
            displays.remove(owner);
            if (n != null) complete(n, false);
          }; break;
        }
        default: result.notImplemented(); return;
      }
    } catch (RuntimeException error) {
      result.error("animation_arguments", error.toString(), null); return;
    }
    operations.addLast(operation);
    if (!flushPosted) { flushPosted = true; ui.post(flush); }
    result.success(null);
  }

  @Override public void onHostResume() { assertUi(); resumed = true; scheduleFrame(); }
  @Override public void onHostPause() {
    assertUi(); resumed = false;
    if (framePosted) ReactChoreographer.getInstance().removeFrameCallback(
        ReactChoreographer.CallbackType.NATIVE_ANIMATED_MODULE, frame);
    framePosted = false;
  }
  @Override public void onHostDestroy() { onHostPause(); }
  @Override public void close() {
    assertUi();
    if (closed) return;
    onHostPause(); closed = true;
    context.removeLifecycleEventListener(this);
    channel.setMethodCallHandler(null);
    ui.removeCallbacks(flush); operations.clear(); nodes.clear(); flushPosted = false;
    displays.clear(); latestEpochs.clear(); releasedOwners.clear();
    if (ownsMessages) messages.close();
  }
}
