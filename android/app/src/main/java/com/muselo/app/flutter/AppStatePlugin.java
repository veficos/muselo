package com.muselo.app.flutter;

import androidx.annotation.NonNull;
import androidx.lifecycle.Lifecycle;
import androidx.lifecycle.LifecycleEventObserver;
import androidx.lifecycle.LifecycleOwner;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.embedding.engine.plugins.lifecycle.HiddenLifecycleReference;
import io.flutter.plugin.common.MethodChannel;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;
import java.lang.ref.WeakReference;
import android.app.Activity;

/** 应用前后台状态（沿用原 AppState 语义）：跟随 Activity 生命周期变化，与窗口焦点无关。 */
public final class AppStatePlugin implements FlutterPlugin, ActivityAware, LifecycleEventObserver {
  private enum HostState { BEFORE_CREATE, BEFORE_RESUME, RESUMED }
  private HostState hostState = HostState.BEFORE_CREATE;
  private String appState = "background";
  private Lifecycle lifecycle;
  private MethodChannel channel;
  private WeakReference<Activity> lastActivity = new WeakReference<>(null);
  // 每换一个 Activity 实例自增；Dart 侧据此判断 appActivityReady / appActivityDestroyed 属于哪一代。
  private int activityGeneration;
  private int destroyedGeneration;

  /** 若引擎尚未注册本插件则注册一个，可重复调用。 */
  public static void install(FlutterEngine engine) {
    if (!engine.getPlugins().has(AppStatePlugin.class)) engine.getPlugins().add(new AppStatePlugin());
  }

  /**
   * 由 Activity.onDestroy 显式调用：Activity 销毁可能发生在 Fragment / 插件 detach、观察者
   * 已移除之后，生命周期回调此时收不到，需要手动补发 appActivityDestroyed。同一代只发一次。
   */
  public static void notifyActivityDestroyed(FlutterEngine engine, Activity activity) {
    if (engine == null) return;
    AppStatePlugin plugin = (AppStatePlugin) engine.getPlugins().get(AppStatePlugin.class);
    if (plugin == null || plugin.channel == null || plugin.lastActivity.get() != activity
        || plugin.activityGeneration == plugin.destroyedGeneration) return;
    plugin.destroyedGeneration = plugin.activityGeneration;
    plugin.channel.invokeMethod("appActivityDestroyed",
        Collections.singletonMap("activity_generation", plugin.activityGeneration));
  }

  @Override public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    channel = new MethodChannel(binding.getBinaryMessenger(), "com.muselo.app/appState");
    channel.setMethodCallHandler((call, result) -> {
      if ("getConstants".equals(call.method)) {
        Map<String, Object> constants = new HashMap<>();
        constants.put("initialAppState", appState);
        constants.put("initialReadyActivityGeneration", hostState == HostState.RESUMED ? activityGeneration : 0);
        result.success(constants);
      } else if ("getCurrentAppState".equals(call.method)) {
        result.success(Collections.singletonMap("app_state", appState));
      } else result.notImplemented();
    });
  }

  private void emit(String state) {
    appState = state;
    if (channel != null) channel.invokeMethod("appStateDidChange", Collections.singletonMap("app_state", state));
  }

  private void resume() {
    if (hostState != HostState.RESUMED) emit("active");
    hostState = HostState.RESUMED;
  }

  private void pause() {
    // 还没 resume 过就 pause：补一次 active，让 Dart 侧看到完整的前台→后台切换。
    if (hostState == HostState.BEFORE_CREATE) {
      emit("active");
      emit("background");
    } else if (hostState == HostState.RESUMED) emit("background");
    hostState = HostState.BEFORE_RESUME;
  }

  private void destroy() {
    if (hostState == HostState.RESUMED) emit("background");
    hostState = HostState.BEFORE_CREATE;
  }

  @Override public void onStateChanged(@NonNull LifecycleOwner owner, @NonNull Lifecycle.Event event) {
    if (owner.getLifecycle() != lifecycle) return;
    if (event == Lifecycle.Event.ON_RESUME) {
      resume();
      channel.invokeMethod("appActivityReady", Collections.singletonMap("activity_generation", activityGeneration));
    }
    else if (event == Lifecycle.Event.ON_PAUSE) pause();
    else if (event == Lifecycle.Event.ON_DESTROY) destroy();
  }

  @Override public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
    detachActivity();
    Activity activity = binding.getActivity();
    if (lastActivity.get() != activity) {
      lastActivity = new WeakReference<>(activity);
      activityGeneration++;
    }
    lifecycle = binding.getActivity() instanceof LifecycleOwner
        ? ((LifecycleOwner) binding.getActivity()).getLifecycle()
        : ((HiddenLifecycleReference) binding.getLifecycle()).getLifecycle();
    lifecycle.addObserver(this);
  }

  private void detachActivity() {
    if (lifecycle == null) return;
    lifecycle.removeObserver(this);
    lifecycle = null;
    destroy();
  }

  @Override public void onDetachedFromActivityForConfigChanges() { detachActivity(); }
  @Override public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
    onAttachedToActivity(binding);
  }
  @Override public void onDetachedFromActivity() { detachActivity(); }

  @Override public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    channel.setMethodCallHandler(null);
    channel = null;
    detachActivity();
    appState = "background";
    hostState = HostState.BEFORE_CREATE;
    lastActivity.clear();
    activityGeneration = 0;
    destroyedGeneration = 0;
  }
}
