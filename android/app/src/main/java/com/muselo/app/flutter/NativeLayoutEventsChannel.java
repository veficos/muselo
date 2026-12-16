package com.muselo.app.flutter;

import android.os.Looper;
import com.facebook.react.bridge.LifecycleEventListener;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.modules.core.ChoreographerCompat;
import com.facebook.react.modules.core.ReactChoreographer;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Actual Flutter geometry staged into RN's layout-event frame dispatch phase.
 * Mirrors the non-Fabric EventDispatcherImpl TIMERS_EVENTS producer boundary;
 * it shares runtime delivery FIFO with NativeTimingChannel, never a timeout.
 */
public final class NativeLayoutEventsChannel implements LifecycleEventListener, AutoCloseable {
  private final ReactApplicationContext context;
  private final NativeRuntimeMessageQueue runtime;
  private final MethodChannel channel;
  private final LinkedHashMap<String, Map<String, Object>> staged = new LinkedHashMap<>();
  private boolean resumed, posted, closed;
  private final ChoreographerCompat.FrameCallback frame = new ChoreographerCompat.FrameCallback() {
    @Override public void doFrame(long frameTimeNanos) {
      assertUi();
      posted = false;
      if (closed || !resumed) return;
      post();
      if (staged.isEmpty()) return;
      final List<Map<String, Object>> batch = new ArrayList<>(staged.values());
      staged.clear();
      runtime.emit(() -> { if (!closed) channel.invokeMethod("events", batch); });
    }
  };
  public NativeLayoutEventsChannel(BinaryMessenger messenger, ReactApplicationContext context,
      NativeRuntimeMessageQueue runtime) {
    assertUi();
    this.context = context;
    this.runtime = runtime;
    channel = new MethodChannel(messenger, "com.muselo.app/layoutEvents");
    channel.setMethodCallHandler((call, result) -> {
      assertUi();
      if (closed) { result.error("layout_closed", "Layout owner closed", null); return; }
      if ("stage".equals(call.method)) {
        if (!(call.arguments instanceof Map)) { result.error("layout_arguments", "Expected map", null); return; }
        Map<?, ?> raw = (Map<?, ?>) call.arguments;
        Object owner = raw.get("owner"), event = raw.get("event"), payload = raw.get("payload");
        if (!(owner instanceof Number) || !(event instanceof String) || !(payload instanceof Map)) {
          result.error("layout_arguments", "Expected owner/event/payload", null); return;
        }
        Map<String, Object> value = new LinkedHashMap<>();
        value.put("owner", ((Number) owner).intValue());
        value.put("event", event); value.put("payload", payload);
        String key = ((Number) owner).intValue() + ":" + event;
        staged.remove(key); staged.put(key, value);
        if (resumed) post();
        result.success(null);
      } else if ("remove".equals(call.method) && call.arguments instanceof Number) {
        int owner = ((Number) call.arguments).intValue();
        staged.entrySet().removeIf(entry -> ((Number) entry.getValue().get("owner")).intValue() == owner);
        result.success(null);
      } else result.notImplemented();
    });
    context.addLifecycleEventListener(this);
  }
  private static void assertUi() {
    if (Looper.myLooper() != Looper.getMainLooper()) throw new IllegalStateException("Layout events require UI");
  }
  private void post() {
    if (posted || closed || !resumed) return;
    posted = true;
    ReactChoreographer.getInstance().postFrameCallback(ReactChoreographer.CallbackType.TIMERS_EVENTS, frame);
  }
  private void stop() {
    if (posted) ReactChoreographer.getInstance().removeFrameCallback(ReactChoreographer.CallbackType.TIMERS_EVENTS, frame);
    posted = false;
  }
  @Override public void onHostResume() { assertUi(); resumed = true; post(); }
  @Override public void onHostPause() { assertUi(); resumed = false; stop(); }
  @Override public void onHostDestroy() { assertUi(); resumed = false; stop(); }
  @Override public void close() {
    assertUi(); if (closed) return;
    closed = true; stop(); staged.clear(); channel.setMethodCallHandler(null);
    context.removeLifecycleEventListener(this);
  }
}
