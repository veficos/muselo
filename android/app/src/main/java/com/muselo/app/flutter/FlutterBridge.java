package com.muselo.app.flutter;

import android.os.Handler;
import android.os.Looper;

import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.NativeArgumentsParseException;
import com.facebook.react.bridge.UnexpectedNativeTypeException;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;
import com.facebook.react.bridge.ReactMethod;
import com.facebook.react.bridge.ReadableArray;
import com.facebook.react.bridge.ReadableMap;

import java.lang.reflect.Constructor;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * 把原 RN 原生模块（@ReactMethod）原样挂到 Flutter MethodChannel 上。
 * Dart 端以有序 List 传参，单个 Map 参数也放入 List，禁止依赖 HashMap 遍历顺序。
 * channel: com.muselo.app/<channelName>，事件: com.muselo.app/<channelName>_event（事件 Map 中含 name 字段）
 */
public class FlutterBridge {
  private static final Handler mainHandler = new Handler(Looper.getMainLooper());
  private final ReactContextBaseJavaModule module;
  private final NativeModuleQueue queue;
  private final MethodChannel channel;
  private final EventChannel eventChannel;
  private final Map<String, Method> methods = new HashMap<>();

  public static FlutterBridge register(BinaryMessenger messenger, ReactApplicationContext context, NativeModuleQueue queue, String moduleClass, String channelName) {
    try {
      Class<?> cls = Class.forName(moduleClass);
      Constructor<?> ctor = cls.getDeclaredConstructor(ReactApplicationContext.class);
      ctor.setAccessible(true);
      ReactContextBaseJavaModule m = (ReactContextBaseJavaModule) ctor.newInstance(context);
      return new FlutterBridge(messenger, m, queue, channelName);
    } catch (InvocationTargetException error) {
      Throwable cause = error.getCause();
      if (cause instanceof RuntimeException) throw (RuntimeException) cause;
      if (cause instanceof Error) throw (Error) cause;
      throw new RuntimeException("Cannot construct native module " + moduleClass, cause);
    } catch (ReflectiveOperationException error) {
      throw new IllegalStateException("Cannot register native module " + moduleClass, error);
    }
  }

  private final List<EventChannel.EventSink> sinks = new ArrayList<>();

  private FlutterBridge(BinaryMessenger messenger, ReactContextBaseJavaModule module, NativeModuleQueue queue, String channelName) {
    this.module = module;
    this.queue = queue;
    for (Method m : module.getClass().getDeclaredMethods()) {
      if (m.isAnnotationPresent(ReactMethod.class)) {
        m.setAccessible(true);
        methods.put(m.getName(), m);
      }
    }
    channel = new MethodChannel(messenger, "com.muselo.app/" + channelName);
    channel.setMethodCallHandler((call, result) -> {
      if (!"lyricDesktop".equals(channelName) || !"showDesktopLyric".equals(call.method)) {
        queue.execute(() -> onMethodCall(call, result));
        return;
      }
      ReactApplicationContext context = module.getReactApplicationContext();
      Object token = context.beginDesktopLyricShow();
      boolean enqueued = false;
      try {
        enqueued = queue.execute(() -> {
          try { onMethodCall(call, result); }
          finally { context.finishDesktopLyricShow(token); }
        });
      } finally {
        if (!enqueued) context.finishDesktopLyricShow(token);
      }
    });
    eventChannel = new EventChannel(messenger, "com.muselo.app/" + channelName + "_event");
    eventChannel.setStreamHandler(new EventChannel.StreamHandler() {
      @Override
      public void onListen(Object arguments, EventChannel.EventSink events) { sinks.add(events); }
      @Override
      public void onCancel(Object arguments) { sinks.clear(); }
    });
  }

  public void emit(Map<String, Object> event) {
    for (EventChannel.EventSink sink : new ArrayList<>(sinks)) sink.success(event);
  }

  public void detach() {
    channel.setMethodCallHandler(null);
    eventChannel.setStreamHandler(null);
    sinks.clear();
  }

  public void invalidate() { module.invalidate(); }

  private static String nativeString(String value) {
    int end = value.indexOf('\0');
    return end < 0 ? value : value.substring(0, end);
  }

  private static Object nativeValue(Object value) {
    if (value instanceof String) return nativeString((String) value);
    if (value instanceof Map) {
      Map<String, Object> result = new LinkedHashMap<>();
      for (Map.Entry<?, ?> entry : ((Map<?, ?>) value).entrySet()) {
        result.put(nativeString((String) entry.getKey()), nativeValue(entry.getValue()));
      }
      return result;
    }
    if (value instanceof Collection) {
      List<Object> result = new ArrayList<>();
      for (Object item : (Collection<?>) value) result.add(nativeValue(item));
      return result;
    }
    return value;
  }

  private static double argumentDouble(Object value) {
    if (value instanceof Number) value = ((Number) value).doubleValue();
    return ((Double) value).doubleValue();
  }

  @SuppressWarnings("unchecked")
  private static Object convertArg(Object v, Class<?> type) {
    if (type == boolean.class || type == Boolean.class) return ((Boolean) v).booleanValue();
    if (type == int.class || type == Integer.class) return (int) argumentDouble(v);
    if (type == float.class || type == Float.class) return (float) argumentDouble(v);
    if (type == double.class || type == Double.class) return argumentDouble(v);
    if (v == null) return null;
    if (type == ReadableMap.class || com.facebook.react.bridge.WritableMap.class.isAssignableFrom(type)) {
      return new ReadableMap((Map<String, Object>) nativeValue(v));
    }
    if (ReadableArray.class.isAssignableFrom(type)) return new ReadableArray((Collection<?>) nativeValue(v));
    if (type == long.class || type == Long.class) return ((Number) v).longValue();
    if (type == String.class) return nativeString((String) v);
    return v;
  }

  private void onMethodCall(MethodCall call, MethodChannel.Result result) {
    Method m = methods.get(call.method);
    if (m == null) {
      result.notImplemented();
      return;
    }
    final boolean[] done = {false};
    Class<?>[] types = m.getParameterTypes();
    List<Object> rawArgs = new ArrayList<>();
    Object a = call.arguments;
    if (a instanceof List) rawArgs.addAll((List<?>) a);
    else if (a != null) throw new NativeArgumentsParseException("Expected an ordered argument list for " + call.method);
    int expected = 0;
    for (Class<?> type : types) if (type != Promise.class) expected++;
    if (rawArgs.size() != expected) throw new NativeArgumentsParseException(module.getName() + "." + call.method + " got " + rawArgs.size() + " arguments, expected " + expected);

    Object[] args = new Object[types.length];
    boolean hasPromise = false;
    int ri = 0;
    for (int i = 0; i < types.length; i++) {
      if (types[i] == Promise.class) {
        hasPromise = true;
        args[i] = new Promise() {
          private void finish(Runnable r) {
            synchronized (done) {
              if (done[0]) return;
              done[0] = true;
            }
            mainHandler.post(r);
          }
          @Override public void resolve(Object value) { finish(() -> result.success(value)); }
          @Override public void reject(String code, String message) { reject(code, message, null); }
          @Override public void reject(String code, Throwable e) { reject(code, null, e); }
          @Override public void reject(Throwable e) { reject(null, null, e); }
          @Override public void reject(String message) { reject(null, message, null); }
          @Override public void reject(String code, String message, Throwable e) {
            synchronized (done) {
              if (done[0]) return;
            }
            String errorCode = code == null ? "EUNSPECIFIED" : code;
            String errorMessage = message != null ? message
                : e != null ? e.getMessage() : "Error not specified.";
            Map<String, Object> details = new HashMap<>();
            details.put("code", errorCode);
            details.put("message", errorMessage);
            details.put("userInfo", null);
            List<Map<String, Object>> nativeStack = new ArrayList<>();
            if (e != null) {
              StackTraceElement[] frames = e.getStackTrace();
              for (int at = 0; at < frames.length && at < 50; at++) {
                StackTraceElement frame = frames[at];
                Map<String, Object> item = new HashMap<>();
                item.put("class", frame.getClassName());
                item.put("file", frame.getFileName());
                item.put("lineNumber", frame.getLineNumber());
                item.put("methodName", frame.getMethodName());
                nativeStack.add(item);
              }
            }
            details.put("nativeStackAndroid", nativeStack);
            finish(() -> result.error(errorCode, errorMessage, details));
          }
        };
      } else {
        try {
          args[i] = convertArg(rawArgs.get(ri), types[i]);
        } catch (UnexpectedNativeTypeException | NullPointerException error) {
          throw new NativeArgumentsParseException(error.getMessage()
              + " (constructing arguments for " + module.getName() + "." + call.method
              + " at argument index " + ri + ")", error);
        }
        ri++;
      }
    }
    try {
      Object ret = m.invoke(module, args);
      if (!hasPromise) mainHandler.post(() -> result.success(ret));
    } catch (InvocationTargetException error) {
      if (error.getCause() instanceof RuntimeException) {
        throw (RuntimeException) error.getCause();
      }
      throw new RuntimeException("Could not invoke " + module.getName() + "." + call.method, error);
    } catch (IllegalArgumentException | IllegalAccessException error) {
      throw new RuntimeException("Could not invoke " + module.getName() + "." + call.method, error);
    }
  }
}
