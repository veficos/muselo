package com.muselo.app.flutter;

import android.app.Activity;
import android.os.Build;
import android.view.View;
import android.view.Window;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import androidx.annotation.NonNull;
import androidx.core.view.ViewCompat;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.util.Map;

/**
 * 通道 com.muselo.app/windowStatusBar：状态栏样式、颜色、隐藏与沉浸。状态由引擎持有，
 * Activity 重建后通过 [restoreCurrentState] 重新应用；Activity 引用随 ActivityAware 回调更新。
 */
public final class WindowStatusBarPlugin implements FlutterPlugin, ActivityAware,
    MethodChannel.MethodCallHandler {
  private MethodChannel channel;
  private Activity activity;
  private Integer defaultColor, color;
  private String style;
  private Boolean hidden, translucent;

  public static void install(FlutterEngine engine) {
    if (!engine.getPlugins().has(WindowStatusBarPlugin.class)) {
      engine.getPlugins().add(new WindowStatusBarPlugin());
    }
  }

  @Override public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    channel = new MethodChannel(binding.getBinaryMessenger(), "com.muselo.app/windowStatusBar");
    channel.setMethodCallHandler(this);
  }
  @Override public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    channel.setMethodCallHandler(null);
    channel = null;
    activity = null;
    defaultColor = color = null;
    style = null;
    hidden = translucent = null;
  }
  @Override public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
    activity = binding.getActivity();
    if (activity.getWindow().peekDecorView() != null) restoreCurrentState();
  }
  /** 把已记录的状态重新应用到当前 Activity 窗口（只应用设置过的项）。 */
  public void restoreCurrentState() {
    if (style != null) applyStyle();
    if (color != null) applyColor();
    if (hidden != null) applyHidden();
    if (translucent != null) applyTranslucent();
  }
  @Override public void onDetachedFromActivityForConfigChanges() { activity = null; }
  @Override public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
    onAttachedToActivity(binding);
  }
  @Override public void onDetachedFromActivity() { activity = null; }

  @Override public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
    if (call.method.equals("defaults")) {
      // 首次查询时记下窗口原始状态栏颜色（强制不透明），之后一直返回这个值。
      if (defaultColor == null) {
        defaultColor = activity == null ? 0xff000000 : activity.getWindow().getStatusBarColor() | 0xff000000;
      }
      result.success(defaultColor.longValue() & 0xffffffffL);
    } else if (call.method.equals("setStyle")) {
      style = (String) call.arguments;
      applyStyle();
      result.success(null);
    } else if (call.method.equals("apply")) {
      Map<?, ?> values = (Map<?, ?>) call.arguments;
      style = (String) values.get("style");
      color = ((Number) values.get("color")).intValue();
      applyStyle();
      applyColor();
      if (values.containsKey("hidden")) {
        hidden = (Boolean) values.get("hidden");
        applyHidden();
      }
      if (values.containsKey("translucent")) {
        translucent = (Boolean) values.get("translucent");
        applyTranslucent();
      }
      result.success(null);
    } else result.notImplemented();
  }

  private void applyStyle() {
    if (activity == null) return;
    Window window = activity.getWindow();
    boolean dark = "dark-content".equals(style);
    if (Build.VERSION.SDK_INT > 30) {
      WindowInsetsController controller = window.getInsetsController();
      if (controller != null) controller.setSystemBarsAppearance(
          dark ? WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS : 0,
          WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS);
    } else {
      View decor = window.getDecorView();
      int flags = decor.getSystemUiVisibility();
      decor.setSystemUiVisibility(dark ? flags | View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
          : flags & ~View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR);
    }
  }
  private void applyColor() {
    if (activity == null) return;
    activity.getWindow().addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
    activity.getWindow().setStatusBarColor(color);
  }
  private void applyHidden() {
    if (activity == null) return;
    Window window = activity.getWindow();
    if (hidden) {
      window.addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
      window.clearFlags(WindowManager.LayoutParams.FLAG_FORCE_NOT_FULLSCREEN);
    } else {
      window.addFlags(WindowManager.LayoutParams.FLAG_FORCE_NOT_FULLSCREEN);
      window.clearFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
    }
  }
  private void applyTranslucent() {
    if (activity == null) return;
    View decor = activity.getWindow().getDecorView();
    // 沉浸模式：吃掉顶部 inset，让内容画到状态栏下面。
    decor.setOnApplyWindowInsetsListener(translucent ? (view, insets) -> {
      android.view.WindowInsets applied = view.onApplyWindowInsets(insets);
      return applied.replaceSystemWindowInsets(applied.getSystemWindowInsetLeft(), 0,
          applied.getSystemWindowInsetRight(), applied.getSystemWindowInsetBottom());
    } : null);
    ViewCompat.requestApplyInsets(decor);
  }
}
