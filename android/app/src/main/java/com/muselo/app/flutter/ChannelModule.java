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
 * 一个原生模块：方法通道名为 com.muselo.app/&lt;name&gt;，事件流通道为 com.muselo.app/&lt;name&gt;_event。
 * Dart 侧按顺序以 List 传参；调用在宿主的工作线程上按序执行，回复切回主线程发出。
 */
public abstract class ChannelModule {
  /** 一次性回复：只有第一次 success / error 生效，之后的调用被忽略，可在任意线程调用。 */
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

  /** 在主线程、调用入队之前执行。 */
  protected void beforeCall(MethodCall call) {}
  /** 在 worker 线程、调用执行完（或抛错）之后执行。 */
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
   * 处理一次调用，未知方法返回 false。返回 true 的方法必须回复（立即或稍后）。
   * 抛出的异常会被转换成 error 回复。
   */
  protected abstract boolean handle(String method, List<?> args, Reply reply) throws Exception;

  /** 把 {name, ...payload} 发给所有监听者，在主线程派发。 */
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

  // 参数读取助手：索引越界或值为 null 时 str / map / list 返回 null。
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
