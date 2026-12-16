package com.facebook.react.bridge;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;

import com.facebook.react.modules.core.DeviceEventManagerModule;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArraySet;
import com.facebook.react.common.LifecycleState;

/**
 * Flutter 移植：RN ReactApplicationContext 兼容层。
 * 事件经 emitter 发送到 Flutter EventChannel（由 FlutterBridge 设置）。
 */
public class ReactApplicationContext extends ReactContext {
  public interface EventSink { void send(Map<String, Object> event); }

  private Activity currentActivity;
  private final java.util.concurrent.ConcurrentHashMap<Class<?>, Object> nativeModules =
      new java.util.concurrent.ConcurrentHashMap<>();
  public <T> T getNativeModule(Class<T> type) { return type.cast(nativeModules.get(type)); }
  public <T> void registerNativeModule(Class<T> type, T module) { nativeModules.put(type, module); }
  public <T> void unregisterNativeModule(Class<T> type, T module) { nativeModules.remove(type, module); }
  private volatile EventSink eventSink;
  // A successful desktop window belongs to the engine's application session,
  // independently of the lifetime of any individual audio Service.
  private boolean desktopLyricSessionStarted;
  private boolean desktopLyricSessionClosed;
  private final java.util.Set<Object> pendingDesktopLyricShows =
      java.util.Collections.newSetFromMap(new java.util.IdentityHashMap<>());

  // Called at platform-main MethodChannel ingress, before native-queue dispatch.
  // Service disposal also runs on platform main, so it cannot miss an admitted show.
  public synchronized Object beginDesktopLyricShow() {
    if (eventSink == null || desktopLyricSessionClosed) return null;
    Object token = new Object();
    pendingDesktopLyricShows.add(token);
    return token;
  }

  public synchronized void finishDesktopLyricShow(Object token) {
    // Identity removal is idempotent, including late completion after detach.
    pendingDesktopLyricShows.remove(token);
  }

  public synchronized void markDesktopLyricSessionStarted() {
    if (eventSink != null && !desktopLyricSessionClosed) desktopLyricSessionStarted = true;
  }

  public synchronized boolean hasDesktopLyricSession() {
    return eventSink != null && !desktopLyricSessionClosed &&
        (desktopLyricSessionStarted || !pendingDesktopLyricShows.isEmpty());
  }

  private final CopyOnWriteArraySet<LifecycleEventListener> lifecycleListeners = new CopyOnWriteArraySet<>();
  private final CopyOnWriteArraySet<ActivityEventListener> activityListeners = new CopyOnWriteArraySet<>();
  private volatile LifecycleState lifecycleState = LifecycleState.BEFORE_CREATE;
  private final Handler mainHandler = new Handler(Looper.getMainLooper());

  public ReactApplicationContext(Context base) { super(base.getApplicationContext()); }

  public void setCurrentActivity(Activity activity) { this.currentActivity = activity; }
  public Activity getCurrentActivity() { return currentActivity; }
  public void addActivityEventListener(ActivityEventListener listener) {
    activityListeners.add(listener);
  }
  public void removeActivityEventListener(ActivityEventListener listener) {
    activityListeners.remove(listener);
  }
  public void onActivityResult(Activity activity, int requestCode, int resultCode, Intent data) {
    // RN ReactContext keeps a snapshot of listeners during dispatch. A module
    // may remove or replace its listener while processing this result.
    for (ActivityEventListener listener : activityListeners) {
      try { listener.onActivityResult(activity, requestCode, resultCode, data); }
      catch (RuntimeException error) { getExceptionHandler().handleException(error); }
    }
  }
  public void onNewIntent(Activity activity, Intent intent) {
    currentActivity = activity;
    for (ActivityEventListener listener : activityListeners) {
      try { listener.onNewIntent(intent); }
      catch (RuntimeException error) { getExceptionHandler().handleException(error); }
    }
  }
  public synchronized void setEventSink(EventSink sink) {
    this.eventSink = sink;
    if (sink == null) {
      desktopLyricSessionClosed = true;
      desktopLyricSessionStarted = false;
      pendingDesktopLyricShows.clear();
    }
  }
  public boolean hasActiveReactInstance() { return eventSink != null; }
  public LifecycleState getLifecycleState() { return lifecycleState; }
  public void addLifecycleEventListener(LifecycleEventListener listener) {
    lifecycleListeners.add(listener);
    if (hasActiveReactInstance() && lifecycleState == LifecycleState.RESUMED) {
      mainHandler.post(() -> {
        if (lifecycleListeners.contains(listener)) listener.onHostResume();
      });
    }
  }
  public void removeLifecycleEventListener(LifecycleEventListener listener) {
    lifecycleListeners.remove(listener);
  }
  public void onHostResume(Activity activity) {
    lifecycleState = LifecycleState.RESUMED;
    currentActivity = activity;
    for (LifecycleEventListener listener : lifecycleListeners) listener.onHostResume();
  }
  public void onHostPause() {
    lifecycleState = LifecycleState.BEFORE_RESUME;
    for (LifecycleEventListener listener : lifecycleListeners) listener.onHostPause();
  }
  public void onHostDestroy() {
    lifecycleState = LifecycleState.BEFORE_CREATE;
    for (LifecycleEventListener listener : lifecycleListeners) listener.onHostDestroy();
    currentActivity = null;
  }
  public void emitDeviceEvent(String name, Object payload) {
    getJSModule(DeviceEventManagerModule.RCTDeviceEventEmitter.class).emit(name, payload);
  }

  public void startActivityForResult(Intent intent, int code, Bundle bundle) {
    if (currentActivity != null) currentActivity.startActivityForResult(intent, code, bundle);
    else {
      intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
      startActivity(intent);
    }
  }

  @SuppressWarnings("unchecked")
  public <T> T getJSModule(Class<T> cls) {
    return (T) (DeviceEventManagerModule.RCTDeviceEventEmitter) (eventName, data) -> {
      Map<String, Object> event = new HashMap<>();
      // Lyric callbacks receive the original payload. Keep the routing name
      // outside it so an optional payload field named "name" is not overwritten.
      if ("lyric-line-play".equals(eventName) || "set-position".equals(eventName)) {
        event.put("payload", data);
      } else if (data instanceof Map) event.putAll((Map<String, Object>) data);
      else if (data != null) event.put("data", data);
      event.put("name", eventName);
      final EventSink sink = eventSink;
      if (sink == null) return;
      mainHandler.post(() -> sink.send(event));
    };
  }
}
