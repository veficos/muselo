package com.muselo.app.flutter;

import android.os.Handler;
import android.os.Looper;
import android.view.Choreographer;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.modules.core.ChoreographerCompat;
import com.facebook.react.modules.core.ReactChoreographer;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMessageCodec;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

/** Engine-owned native queue. JNI carries events; the channel wakes Dart JS work. */
public final class NativeScrollChannel implements AutoCloseable {
  private static final String CHANNEL = "com.muselo.app/scrollDispatcher";
  private static final AtomicLong nextHandle = new AtomicLong(1);
  private static final ConcurrentHashMap<Long, NativeScrollChannel> instances = new ConcurrentHashMap<>();

  private final ReactApplicationContext context;
  private final Handler main = new Handler(Looper.getMainLooper());
  private final MethodChannel channel;
  private final NativeRuntimeMessageQueue messages;
  private final boolean ownsMessages;
  private final Map<Long, Runnable> jsTasks = new HashMap<>();
  private final Object deliveryLock = new Object();
  private final ThreadLocal<List<byte[]>> delivered = new ThreadLocal<>();
  private NativeScrollDispatcher dispatcher;
  private NativeFrameCoordinator frames;
  private volatile NativeViewOperations viewOperations;
  private volatile NativeScrollViewRegistry scrollViews;
  private final ConcurrentHashMap<Long, Float> densities = new ConcurrentHashMap<>();
  private final Map<Integer, ScrollState> scrollStates = new HashMap<>();
  private final Map<Integer, Set<Long>> pendingScrollMounts = new HashMap<>();
  private final Map<Integer, Map<Long, List<ScrollInput>>> pendingScrollInputs = new HashMap<>();
  private long staleScrollInputs;
  private long handle, nextTask = 1;
  private volatile boolean attached = true;

  /** Per-engine callback adapters; all phase queues belong to the original
   * process-wide ReactChoreographer shared with JavaTimerManager. */
  private static final class ReactFrameOwner implements NativeFrameCoordinator.FrameOwner {
    private final ReactChoreographer owner;
    private final List<IdentityHashMap<Choreographer.FrameCallback, Callback>> callbacks =
        new ArrayList<>();

    ReactFrameOwner() {
      assertUiThread();
      ReactChoreographer.initialize();
      owner = ReactChoreographer.getInstance();
      for (ReactChoreographer.CallbackType type : ReactChoreographer.CallbackType.values()) {
        callbacks.add(new IdentityHashMap<>());
      }
    }

    private static void assertUiThread() {
      if (Looper.myLooper() != Looper.getMainLooper()) {
        throw new IllegalStateException("Frame owner adapters require the UI thread");
      }
    }

    private final class Callback extends ChoreographerCompat.FrameCallback {
      final int phase;
      final Choreographer.FrameCallback callback;
      int occurrences;

      Callback(int phase, Choreographer.FrameCallback callback) {
        this.phase = phase;
        this.callback = callback;
      }

      void consumed() {
        if (--occurrences == 0) callbacks.get(phase).remove(callback);
      }

      @Override public void doFrame(long frameTimeNanos) {
        consumed();
        callback.doFrame(frameTimeNanos);
      }
    }

    @Override public void post(int phase, Choreographer.FrameCallback callback) {
      assertUiThread();
      if (callback == null) throw new NullPointerException("Frame callback");
      Callback wrapped = callbacks.get(phase).get(callback);
      if (wrapped == null) {
        wrapped = new Callback(phase, callback);
        callbacks.get(phase).put(callback, wrapped);
      }
      wrapped.occurrences++;
      owner.postFrameCallback(ReactChoreographer.CallbackType.values()[phase], wrapped);
    }

    @Override public void remove(int phase, Choreographer.FrameCallback callback) {
      assertUiThread();
      Callback wrapped = callbacks.get(phase).get(callback);
      if (wrapped == null) wrapped = new Callback(phase, callback);
      else wrapped.consumed();
      owner.removeFrameCallback(ReactChoreographer.CallbackType.values()[phase], wrapped);
    }
  }

  public NativeScrollChannel(BinaryMessenger messenger, ReactApplicationContext context) {
    this(messenger, context, new NativeRuntimeMessageQueue(), true);
  }

  /** Production passes the same engine transport owner to timing and scroll. */
  public NativeScrollChannel(BinaryMessenger messenger, ReactApplicationContext context,
      NativeRuntimeMessageQueue messages) {
    this(messenger, context, messages, false);
  }

  private NativeScrollChannel(BinaryMessenger messenger, ReactApplicationContext context,
      NativeRuntimeMessageQueue messages, boolean ownsMessages) {
    if (messages == null) throw new NullPointerException("Runtime message owner");
    this.context = context;
    this.messages = messages;
    this.ownsMessages = ownsMessages;
    channel = new MethodChannel(messenger, CHANNEL);
    channel.setMethodCallHandler((call, result) -> {
      if (!"open".equals(call.method)) {
        result.notImplemented();
        return;
      }
      result.success(open());
    });
  }

  private void emit(String method, Object arguments) {
    if (!attached) return;
    final byte[] bytes = encode(arguments);
    messages.emit(() -> {
      if (attached) channel.invokeMethod(method, decode(bytes));
    });
  }

  private long open() {
    if (!attached) throw new IllegalStateException("Scroll engine is detached");
    if (dispatcher != null) return handle;
    frames = new NativeFrameCoordinator(new ReactFrameOwner());
    handle = nextHandle.getAndIncrement();
    dispatcher = new NativeScrollDispatcher(context, new NativeScrollDispatcher.Scheduler() {
      @Override public boolean isOnUi() { return Looper.myLooper() == Looper.getMainLooper(); }
      @Override public void postUi(Runnable callback) { main.post(callback); }
      @Override public void postFrame(Runnable callback) {
        frames.post(NativeFrameCoordinator.TIMERS_EVENTS, time -> callback.run());
      }
      @Override public void postJs(Runnable callback) {
        final long task;
        synchronized (jsTasks) {
          task = nextTask++;
          jsTasks.put(task, callback);
        }
        if (!attached) return;
        Map<String, Object> message = new HashMap<>();
        message.put("engine", handle);
        message.put("task", task);
        emit("dispatch", message);
      }
    }, event -> {
      List<byte[]> batch = delivered.get();
      if (batch == null) throw new IllegalStateException("Missing JS batch receiver");
      batch.add(event.data instanceof ScrollPayload ? ((ScrollPayload) event.data).encode() : (byte[]) event.data);
    });
    instances.put(handle, this);
    return handle;
  }

  private static NativeScrollChannel instance(long handle) {
    NativeScrollChannel value = instances.get(handle);
    if (value == null || !value.attached) throw new IllegalStateException("Unknown scroll engine " + handle);
    return value;
  }

  /** Opaque StandardMessageCodec bytes preserve numeric and string payloads. */
  public static void dispatch(long handle, int target, String name, long timestamp,
                              int key, boolean canCoalesce, byte[] payload) {
    NativeScrollChannel value = instance(handle);
    value.dispatcher.dispatch(new NativeScrollDispatcher.Event(
        target, name, timestamp, (short) key, canCoalesce, payload.clone(), null));
  }

  /** Scroll payloads retain physical fields until the native JS runnable runs. */
  private final class ScrollPayload {
    final Map<Object, Object> envelope;
    final long view;
    final List<?> pixels;
    @SuppressWarnings("unchecked")
    ScrollPayload(byte[] bytes) {
      envelope = (Map<Object, Object>) decode(bytes);
      Map<?, ?> scroll = (Map<?, ?>) envelope.remove("scroll");
      view = ((Number) scroll.get("view")).longValue();
      pixels = (List<?>) scroll.get("pixels");
      if (pixels.size() != 6) throw new IllegalArgumentException("Scroll pixel fields");
    }
    @SuppressWarnings("unchecked")
    byte[] encode() {
      float density = densities.getOrDefault(view, 1f);
      Map<Object, Object> data = (Map<Object, Object>) envelope.get("data");
      String[] names = {"contentOffset", "contentSize", "layoutMeasurement"};
      for (int i = 0; i < names.length; i++) {
        Map<String, Object> pair = new HashMap<>();
        pair.put(i == 0 ? "x" : "width", (double) (((Number) pixels.get(i * 2)).floatValue() / density));
        pair.put(i == 0 ? "y" : "height", (double) (((Number) pixels.get(i * 2 + 1)).floatValue() / density));
        data.put(names[i], pair);
      }
      return NativeScrollChannel.encode(envelope);
    }
  }

  public static void dispatchScroll(long handle, int target, String name, long timestamp,
                                    int key, boolean canCoalesce, byte[] payload) {
    NativeScrollChannel value = instance(handle);
    value.dispatcher.dispatch(new NativeScrollDispatcher.Event(
        target, name, timestamp, (short) key, canCoalesce, value.new ScrollPayload(payload), null));
  }

  public static void setDensity(long handle, long view, double density) {
    instance(handle).densities.put(view, (float) density);
  }

  private final class ScrollState {
    final int target;
    final NativeScrollEventState state;
    Long view;
    float density;
    Long generation;
    Map<String, Object> emitted;
    List<Object> listener;
    ScrollState(int target) {
      this.target = target;
      state = new NativeScrollEventState((name, x, y) -> {
        listener = new ArrayList<>();
        listener.add(name); listener.add((double) x); listener.add((double) y);
      }, event -> {
        if (generation != null) density = densities.getOrDefault(view, 1f);
        Map<String, Object> data = new HashMap<>();
        Map<String, Object> inset = new HashMap<>();
        for (String edge : new String[]{"top", "bottom", "left", "right"}) inset.put(edge, 0.0);
        data.put("contentInset", inset);
        String[] names = {"contentOffset", "contentSize", "layoutMeasurement"};
        for (int i = 0; i < names.length; i++) {
          Map<String, Object> pair = new HashMap<>();
          pair.put(i == 0 ? "x" : "width", (double) (event.pixels[2 * i] / density));
          pair.put(i == 0 ? "y" : "height", (double) (event.pixels[2 * i + 1] / density));
          data.put(names[i], pair);
        }
        Map<String, Object> velocity = new HashMap<>();
        velocity.put("x", (double) event.velocityX); velocity.put("y", (double) event.velocityY);
        data.put("velocity", velocity); data.put("target", target); data.put("responderIgnoreScroll", true);
        Map<String, Object> envelope = new HashMap<>();
        envelope.put("target", target); envelope.put("name", event.name);
        envelope.put("timestamp", event.timestamp); envelope.put("key", 0);
        boolean coalesce = event.name.equals("topScroll");
        envelope.put("coalesce", coalesce); envelope.put("data", data);
        emitted = envelope;
        Object payload;
        if (view == null) payload = encode(envelope);
        else {
          Map<String, Object> scroll = new HashMap<>();
          List<Integer> pixels = new ArrayList<>();
          for (int pixel : event.pixels) pixels.add(pixel);
          scroll.put("view", view); scroll.put("pixels", pixels);
          Map<String, Object> withScroll = new HashMap<>(envelope);
          withScroll.put("scroll", scroll);
          payload = new ScrollPayload(encode(withScroll));
        }
        dispatcher.dispatch(new NativeScrollDispatcher.Event(target, event.name,
            event.timestamp, (short) 0, coalesce, payload, null));
      });
    }
  }

  public static void registerScrollState(long handle, int target) {
    NativeScrollChannel value = instance(handle);
    synchronized (value) {
      if (!value.attached) throw new IllegalStateException("Scroll engine is detached");
      if (value.scrollStates.containsKey(target)) throw new IllegalStateException("Duplicate scroll target " + target);
      value.scrollStates.put(target, value.new ScrollState(target));
    }
  }

  public static void unregisterScrollState(long handle, int target) {
    NativeScrollChannel value = instance(handle);
    synchronized (value) {
      ScrollState state = value.scrollStates.get(target);
      if (state != null && state.generation == null) value.scrollStates.remove(target);
    }
  }

  /** Actual event generation uses native clocks; arguments contain no timestamps. */
  public static byte[] scrollInput(long handle, int target, byte[] encoded) {
    NativeScrollChannel value = instance(handle);
    Map<?, ?> input = (Map<?, ?>) decode(encoded);
    List<?> raw = (List<?>) input.get("pixels");
    if (raw.size() != 6) throw new IllegalArgumentException("Scroll pixel fields");
    int[] pixels = new int[6];
    for (int i = 0; i < pixels.length; i++) pixels[i] = ((Number) raw.get(i)).intValue();
    synchronized (value) {
      if (!value.attached) throw new IllegalStateException("Scroll engine is detached");
      ScrollState scroll = value.scrollStates.get(target);
      if (scroll == null) throw new IllegalStateException("Unknown scroll target " + target);
      synchronized (scroll.state) {
        scroll.emitted = null; scroll.listener = null;
        if (scroll.generation == null) {
          scroll.view = input.get("view") == null ? null : ((Number) input.get("view")).longValue();
          scroll.density = ((Number) input.get("density")).floatValue();
        }
        scroll.state.configure(pixels, ((Number) input.get("throttle")).intValue(),
            (Boolean) input.get("content"), (Boolean) input.get("dispatcher"));
        String name = (String) input.get("name");
        if (name == null) scroll.state.notifyScroll();
        else scroll.state.emit(name, ((Number) input.get("vx")).floatValue(), ((Number) input.get("vy")).floatValue());
        Map<String, Object> result = new HashMap<>();
        result.put("event", scroll.emitted); result.put("listener", scroll.listener);
        result.put("vx", (double) scroll.state.velocityX()); result.put("vy", (double) scroll.state.velocityY());
        result.put("lastDispatch", scroll.state.lastDispatch());
        return encode(result);
      }
    }
  }

  private synchronized NativeViewOperations views() {
    if (!attached) throw new IllegalStateException("Scroll engine is detached");
    if (viewOperations == null) {
      scrollViews = new NativeScrollViewRegistry(new NativeScrollViewRegistry.Events() {
        @Override public NativeScrollEventState create(int target, long generation, long viewId) {
          synchronized (NativeScrollChannel.this) {
            ScrollState scroll = scrollStates.get(target);
            if (scroll == null) {
              scroll = new ScrollState(target);
              if (attached) scrollStates.put(target, scroll);
            }
            if (scroll.generation != null) throw new IllegalStateException("Mounted scroll event owner already exists");
            scroll.generation = generation; scroll.view = viewId;
            scroll.density = densities.getOrDefault(viewId, 1f);
            main.post(() -> drainScrollInputs(target, generation));
            return scroll.state;
          }
        }
        @Override public void drop(int target, long generation) {
          synchronized (NativeScrollChannel.this) {
            ScrollState scroll = scrollStates.get(target);
            if (scroll != null && Long.valueOf(generation).equals(scroll.generation)) scrollStates.remove(target);
            staleScrollInputs += removePendingScrollInputs(target, generation).size();
            removePendingScrollMount(target, generation);
          }
        }
        @Override public boolean hasPendingPhysicalInput(int target, long generation) {
          synchronized (NativeScrollChannel.this) {
            Map<Long, List<ScrollInput>> generations = pendingScrollInputs.get(target);
            if (generations == null) return false;
            List<ScrollInput> inputs = generations.get(generation);
            if (inputs == null) return false;
            for (ScrollInput input : inputs) if (input.name == null && input.updatePosition) return true;
            return false;
          }
        }
      }, state -> {
        if (!attached) return;
        Map<String, Object> message = state.snapshot();
        message.put("engine", handle);
        emit("scrollState", message);
      }, view -> densities.getOrDefault(view, 1f), context);
      viewOperations = new NativeViewOperations(context, frames, main,
          view -> densities.getOrDefault(view, 1f), (callback, result) -> {
            if (!attached) return;
            Map<String, Object> message = new HashMap<>();
            message.put("engine", handle); message.put("callback", callback); message.put("result", result);
            emit("measure", message);
          }, scrollViews);
    }
    return viewOperations;
  }

  public static void createView(long handle, long tag, long view, boolean rooted) {
    instance(handle).views().create(tag, view, rooted);
  }

  public static void submitViewBatch(long handle, byte[] encoded) {
    instance(handle).views().submit((List<?>) decode(encoded));
  }

  public static void createClippingNode(long handle, long node, int kind,
                                        int target, long generation, long view) {
    NativeScrollChannel channel = instance(handle);
    NativeViewOperations queue = channel.views();
    Runnable create = channel.scrollViews.create(node, kind, target, generation, view);
    if (kind == NativeClippingNode.Kind.SCROLL.ordinal()) {
      synchronized (channel) {
        channel.pendingScrollMounts.computeIfAbsent(target, key -> new HashSet<>()).add(generation);
      }
    }
    queue.enqueueCreate(create);
  }

  private static final class ScrollInput {
    final int target, x, y;
    final long generation, inputSequence;
    final String name;
    final float velocityX, velocityY;
    final boolean notifySameOffset, updatePosition;
    ScrollInput(int target, long generation, List<?> encoded) {
      if (encoded.size() < 6 || encoded.size() > 8) throw new IllegalArgumentException("Scroll input fields");
      this.target = target; this.generation = generation;
      name = (String) encoded.get(0);
      if (name != null && !name.equals("topScroll") && !name.equals("topScrollBeginDrag")
          && !name.equals("topScrollEndDrag") && !name.equals("topMomentumScrollBegin")
          && !name.equals("topMomentumScrollEnd")) throw new IllegalArgumentException("Scroll input event");
      x = ((Number) encoded.get(1)).intValue(); y = ((Number) encoded.get(2)).intValue();
      velocityX = ((Number) encoded.get(3)).floatValue();
      velocityY = ((Number) encoded.get(4)).floatValue();
      notifySameOffset = (Boolean) encoded.get(5);
      inputSequence = encoded.size() >= 7 ? ((Number) encoded.get(6)).longValue() : 0;
      if (inputSequence < 0) throw new IllegalArgumentException("Scroll input sequence");
      updatePosition = encoded.size() >= 8 ? (Boolean) encoded.get(7) : true;
    }
    boolean deliver(NativeScrollViewRegistry registry) {
      return registry.input(target, generation, name, x, y, velocityX, velocityY,
          notifySameOffset, inputSequence, updatePosition);
    }
  }

  /** Own all fields now; physical changes and lifecycle events share UI order. */
  public static void enqueueScrollInput(long handle, int target, long generation, byte[] encoded) {
    NativeScrollChannel channel = instance(handle);
    ScrollInput input = new ScrollInput(target, generation, (List<?>) decode(encoded));
    channel.views();
    channel.main.post(() -> channel.deliverScrollInput(input));
  }

  private void removePendingScrollMount(int target, long generation) {
    Set<Long> generations = pendingScrollMounts.get(target);
    if (generations == null) return;
    generations.remove(generation);
    if (generations.isEmpty()) pendingScrollMounts.remove(target);
  }

  private List<ScrollInput> removePendingScrollInputs(int target, long generation) {
    Map<Long, List<ScrollInput>> generations = pendingScrollInputs.get(target);
    if (generations == null) return new ArrayList<>();
    List<ScrollInput> inputs = generations.remove(generation);
    if (generations.isEmpty()) pendingScrollInputs.remove(target);
    return inputs == null ? new ArrayList<>() : inputs;
  }

  private void drainScrollInputs(int target, long generation) {
    final List<ScrollInput> inputs;
    synchronized (this) {
      if (!attached) return;
      inputs = removePendingScrollInputs(target, generation);
      removePendingScrollMount(target, generation);
    }
    for (ScrollInput input : inputs) {
      if (!input.deliver(scrollViews)) {
        synchronized (this) { staleScrollInputs++; }
      }
    }
    scrollViews.finishInputBatch(target, generation);
  }

  private void deliverScrollInput(ScrollInput input) {
    if (!attached) return;
    if (scrollViews.snapshot(input.target, input.generation) == null) {
      synchronized (this) {
        Set<Long> pending = pendingScrollMounts.get(input.target);
        if (pending != null && pending.contains(input.generation)) {
          pendingScrollInputs.computeIfAbsent(input.target, key -> new HashMap<>())
              .computeIfAbsent(input.generation, key -> new ArrayList<>()).add(input);
        } else staleScrollInputs++;
      }
      return;
    }
    drainScrollInputs(input.target, input.generation);
    if (!input.deliver(scrollViews)) {
      synchronized (this) { staleScrollInputs++; }
    }
  }

  public static void enqueueScrollCommand(long handle, int target, long generation,
                                           long requestId, byte[] encoded) {
    NativeScrollChannel channel = instance(handle);
    List<?> command = (List<?>) decode(encoded);
    if (command.size() != 2) throw new IllegalArgumentException("Scroll command envelope");
    Object id = command.get(0);
    if (!(id instanceof Number) && !(id instanceof String)) throw new IllegalArgumentException("Scroll command id");
    List<?> args = (List<?>) command.get(1);
    NativeViewOperations queue = channel.views();
    queue.enqueueCommand(() -> channel.scrollViews.command(target, generation, id, args, requestId));
  }

  /** Observe completed UI state without flushing queues or producing events. */
  public static byte[] scrollViewSnapshot(long handle, int target, long generation) {
    NativeScrollChannel channel = instance(handle);
    NativeScrollViewRegistry registry = channel.scrollViews;
    return encode(registry == null ? null : registry.snapshot(target, generation));
  }

  private static Object decode(byte[] bytes) {
    return StandardMessageCodec.INSTANCE.decodeMessage(ByteBuffer.wrap(bytes).order(ByteOrder.nativeOrder()));
  }

  private static byte[] encode(Object value) {
    if (value == null) return new byte[]{0};
    ByteBuffer encoded = StandardMessageCodec.INSTANCE.encodeMessage(value);
    byte[] bytes = new byte[encoded.position()];
    encoded.flip(); encoded.get(bytes); return bytes;
  }

  /** Called on Dart's JS delivery turn, not when the native notification posts. */
  public static byte[][] runJs(long handle, long task) {
    NativeScrollChannel value = instance(handle);
    synchronized (value.deliveryLock) {
      final Runnable callback;
      synchronized (value.jsTasks) { callback = value.jsTasks.remove(task); }
      if (callback == null) throw new IllegalStateException("Unknown scroll task " + task);
      List<byte[]> batch = new ArrayList<>();
      value.delivered.set(batch);
      try {
        callback.run();
        return batch.toArray(new byte[0][]);
      } finally {
        value.delivered.remove();
      }
    }
  }

  public static boolean hasWork(long handle) { return instance(handle).dispatcher.hasWork(); }

  @Override public synchronized void close() {
    if (!attached) return;
    attached = false;
    if (ownsMessages) messages.close();
    scrollStates.clear();
    pendingScrollMounts.clear();
    pendingScrollInputs.clear();
    channel.setMethodCallHandler(null);
    if (dispatcher != null) {
      instances.remove(handle, this);
      dispatcher.detach();
      if (viewOperations != null) viewOperations.detach();
      if (scrollViews != null) main.post(scrollViews::close);
    }
  }
}
