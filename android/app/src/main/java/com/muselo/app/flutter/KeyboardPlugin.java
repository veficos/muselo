package com.muselo.app.flutter;

import android.app.Activity;
import android.graphics.Rect;
import android.os.Build;
import android.view.View;
import android.view.ViewTreeObserver;
import android.view.WindowInsets;
import androidx.annotation.NonNull;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodChannel;
import java.util.Collections;

/** The keyboard transition portion of RN 0.73 ReactRootView's global listener. */
public final class KeyboardPlugin implements FlutterPlugin, ActivityAware {
  private MethodChannel channel;
  private Activity activity;
  private View root;
  private ViewTreeObserver observer;
  private ViewTreeObserver.OnGlobalLayoutListener globalLayout;
  private View.OnAttachStateChangeListener attachment;
  private final Rect visibleArea = new Rect();
  private boolean keyboardVisible;
  private int keyboardHeight;
  private android.util.DisplayMetrics windowMetrics;
  private int minimumKeyboardHeight;
  private int deviceRotation;

  public static void install(FlutterEngine engine) {
    if (!engine.getPlugins().has(KeyboardPlugin.class)) engine.getPlugins().add(new KeyboardPlugin());
  }

  @Override public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    channel = new MethodChannel(binding.getBinaryMessenger(), "com.muselo.app/keyboard");
  }

  private void emit(boolean shown, int height) {
    if (channel == null || activity == null) return;
    float density = windowMetrics.density;
    channel.invokeMethod(shown ? "keyboardDidShow" : "keyboardDidHide",
        Collections.singletonMap("height", (double) (height / density)));
  }

  private void checkKeyboard() {
    if (root == null || activity == null) return;
    root.getWindowVisibleDisplayFrame(visibleArea);
    if (Build.VERSION.SDK_INT >= 30) {
      WindowInsets insets = root.getRootWindowInsets();
      if (insets == null) return;
      boolean shown = insets.isVisible(WindowInsets.Type.ime());
      int imeBottom = insets.getInsets(WindowInsets.Type.ime()).bottom;
      int barsBottom = insets.getInsets(WindowInsets.Type.systemBars()).bottom;
      int height = shown ? imeBottom - barsBottom : 0;
      if (shown == keyboardVisible) return;
      keyboardVisible = shown;
      emit(shown, height);
    } else {
      int notchHeight = 0;
      if (Build.VERSION.SDK_INT >= 28) {
        WindowInsets insets = root.getRootWindowInsets();
        if (insets != null && insets.getDisplayCutout() != null) {
          notchHeight = insets.getDisplayCutout().getSafeInsetTop();
        }
      }
      int heightDiff = windowMetrics.heightPixels - visibleArea.bottom + notchHeight;
      int minimumHeight = minimumKeyboardHeight;
      if (keyboardHeight != heightDiff && heightDiff > minimumHeight) {
        keyboardHeight = heightDiff;
        keyboardVisible = true;
        emit(true, keyboardHeight);
      } else if (keyboardHeight != 0 && heightDiff <= minimumHeight) {
        keyboardHeight = 0;
        keyboardVisible = false;
        emit(false, 0);
      }
    }
  }

  private void observe(View view) {
    if (root != view || observer != null) return;
    observer = view.getViewTreeObserver();
    observer.addOnGlobalLayoutListener(globalLayout);
  }

  private void unobserve() {
    if (observer != null && observer.isAlive()) observer.removeOnGlobalLayoutListener(globalLayout);
    observer = null;
  }

  @Override public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
    detachActivity();
    activity = binding.getActivity();
    final View view = activity.getWindow().getDecorView();
    root = view;
    windowMetrics = activity.getApplicationContext().getResources().getDisplayMetrics();
    minimumKeyboardHeight = (int) (60 * windowMetrics.density);
    deviceRotation = 0;
    globalLayout = () -> {
      if (root != view) return;
      checkKeyboard();
      int rotation = activity.getWindowManager().getDefaultDisplay().getRotation();
      if (rotation != deviceRotation) {
        deviceRotation = rotation;
        windowMetrics = activity.getApplicationContext().getResources().getDisplayMetrics();
      }
    };
    attachment = new View.OnAttachStateChangeListener() {
      @Override public void onViewAttachedToWindow(View attached) { observe(view); }
      @Override public void onViewDetachedFromWindow(View detached) { if (root == view) unobserve(); }
    };
    view.addOnAttachStateChangeListener(attachment);
    if (view.isAttachedToWindow()) observe(view);
  }

  private void detachActivity() {
    unobserve();
    if (root != null && attachment != null) root.removeOnAttachStateChangeListener(attachment);
    root = null;
    activity = null;
    attachment = null;
    globalLayout = null;
    keyboardVisible = false;
    keyboardHeight = 0;
    windowMetrics = null;
  }

  @Override public void onDetachedFromActivityForConfigChanges() { detachActivity(); }
  @Override public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
    onAttachedToActivity(binding);
  }
  @Override public void onDetachedFromActivity() { detachActivity(); }
  @Override public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    channel = null;
    detachActivity();
  }
}
