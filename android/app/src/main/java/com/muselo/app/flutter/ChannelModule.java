package com.muselo.app.flutter;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * A native module exposed as com.muselo.app/&lt;name&gt; with an event stream on
 * com.muselo.app/&lt;name&gt;_event. Dart passes arguments as an ordered List.
 * Calls run in order on the host's worker thread; replies go back on main.
 */
public abstract class ChannelModule {
  /** One-shot reply; later calls are ignored. */
  public final class Reply {
    private final MethodChannel.Result result;
    private final AtomicBoolean done = new AtomicBoolean();
    Reply(MethodChannel.Result result) { this.result = result; }
    public void success(Object value) {
      if (done.compareAndSet(false, true)) host.main.post(() -> result.success(value));
    }
    public void error(String code, String message) {
      if (done.compareAndSet(false, true)) host.main.post(() -> result.error(code, message, null));
    }
    public void error(Throwable error) {
      error("EUNSPECIFIED", error.getMessage() == null ? error.toString() : error.getMessage());
    }
    void notImplemented() {
      if (done.compareAndSet(false, true)) host.main.post(result::notImplemented);
    }
  }

  protected final ModuleHost host;
  private final MethodChannel channel;
  private final EventChannel events;
  private final List<EventChannel.EventSink> sinks = new ArrayList<>();

  protected ChannelModule(BinaryMessenger messenger, ModuleHost host, String name) {
    this.host = host;
    channel = new MethodChannel(messenger, "com.muselo.app/" + name);
    channel.setMethodCallHandler(this::onMethodCall);
    events = new EventChannel(messenger, "com.muselo.app/" + name + "_event");
    events.setStreamHandler(new EventChannel.StreamHandler() {
      @Override public void onListen(Object arguments, EventChannel.EventSink sink) { sinks.add(sink); }
      @Override public void onCancel(Object arguments) { sinks.clear(); }
    });
  }

  /** Called on main before the call is queued. */
  protected void beforeCall(MethodCall call) {}
  /** Called on the worker after the call ran (or failed). */
  protected void afterCall(MethodCall call) {}

  private void onMethodCall(MethodCall call, MethodChannel.Result result) {
    Reply reply = new Reply(result);
    Object raw = call.arguments;
    List<?> args = raw instanceof List ? (List<?>) raw : Collections.emptyList();
    beforeCall(call);
    host.execute(() -> {
      try {
        if (!handle(call.method, args, reply)) reply.notImplemented();
      } catch (Exception | Error error) {
        reply.error(error);
      } finally {
        afterCall(call);
      }
    });
  }

  /**
   * Handles one call. Returns false for an unknown method. A method that
   * returns true must reply, now or later.
   */
  protected abstract boolean handle(String method, List<?> args, Reply reply) throws Exception;

  /** Sends {name, ...payload} to every listener, on main. */
  public void emit(String name, Map<String, Object> payload) {
    Map<String, Object> event = payload == null ? new HashMap<>() : new HashMap<>(payload);
    event.put("name", name);
    host.main.post(() -> {
      for (EventChannel.EventSink sink : new ArrayList<>(sinks)) sink.success(event);
    });
  }

  public void dispose() {
    channel.setMethodCallHandler(null);
    events.setStreamHandler(null);
    sinks.clear();
  }

  protected static String str(List<?> args, int index) {
    Object value = index < args.size() ? args.get(index) : null;
    return value == null ? null : (String) value;
  }
  protected static boolean bool(List<?> args, int index) {
    return Boolean.TRUE.equals(args.get(index));
  }
  protected static double num(List<?> args, int index) {
    return ((Number) args.get(index)).doubleValue();
  }
  @SuppressWarnings("unchecked")
  protected static Map<String, Object> map(List<?> args, int index) {
    Object value = index < args.size() ? args.get(index) : null;
    return value == null ? null : (Map<String, Object>) value;
  }
  protected static List<?> list(List<?> args, int index) {
    Object value = index < args.size() ? args.get(index) : null;
    return value == null ? null : (List<?>) value;
  }
}
