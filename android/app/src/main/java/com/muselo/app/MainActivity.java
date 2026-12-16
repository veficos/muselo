package com.muselo.app;

import android.os.Bundle;

import androidx.annotation.NonNull;
import androidx.core.view.WindowCompat;

import com.ryanheise.audioservice.AudioServiceFragmentActivity;

import com.muselo.app.flutter.FileSystemLocalePlugin;
import io.flutter.embedding.engine.FlutterEngine;

/**
 * 对应原 RN MainActivity + MainApplication：在 configureFlutterEngine 中安装各引擎插件。
 * 原 Java 原生模块由 NativeModulesPlugin（经 StartupPlugins 安装）通过 FlutterBridge 以 MethodChannel 暴露给 Dart。
 */
public class MainActivity extends AudioServiceFragmentActivity {

  private final androidx.fragment.app.FragmentManager.FragmentLifecycleCallbacks
      flutterHighlightViewCallbacks =
          new androidx.fragment.app.FragmentManager.FragmentLifecycleCallbacks() {
            @Override
            public void onFragmentViewCreated(
                @NonNull androidx.fragment.app.FragmentManager manager,
                @NonNull androidx.fragment.app.Fragment fragment,
                @NonNull android.view.View view,
                Bundle state) {
              if (fragment instanceof io.flutter.embedding.android.FlutterFragment) {
                suppressFlutterContainerHighlight(view);
                com.muselo.app.flutter.RetainedBodyAccessibility.install(view);
              }
            }
          };

  private androidx.appcompat.app.AppCompatDelegate compatDelegate;
  private Bundle compatSavedState;
  private Runnable appearanceUpdate;
  private boolean windowDestroyed;

  @Override
  public void setContentView(android.view.View view) {
    if (compatDelegate == null) {
      compatDelegate = androidx.appcompat.app.AppCompatDelegate.create(this, null);
      compatDelegate.onCreate(compatSavedState);
    }
    compatDelegate.setContentView(view);
  }

  @Override
  public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
    super.configureFlutterEngine(flutterEngine);
    com.muselo.app.flutter.NativeTextChannel.install(flutterEngine);
    com.muselo.app.flutter.WindowStatusBarPlugin.install(flutterEngine);
    if (!flutterEngine.getPlugins().has(com.muselo.app.flutter.SystemProxyPlugin.class)) {
      flutterEngine.getPlugins().add(new com.muselo.app.flutter.SystemProxyPlugin());
    }
    if (!flutterEngine.getPlugins().has(com.rnfs.FlutterDownloadPlugin.class)) {
      flutterEngine.getPlugins().add(new com.rnfs.FlutterDownloadPlugin());
    }
    FileSystemLocalePlugin.install(flutterEngine);
    com.muselo.app.flutter.StartupPlugins.install(flutterEngine);
    com.muselo.app.flutter.KeyboardPlugin.install(flutterEngine);
  }

  @Override
  protected void onCreate(Bundle savedInstanceState) {
    compatSavedState = savedInstanceState;
    getSupportFragmentManager().registerFragmentLifecycleCallbacks(
        flutterHighlightViewCallbacks, true);
    WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
    super.onCreate(savedInstanceState);
    android.view.ViewGroup content = findViewById(android.R.id.content);
    android.view.View child = content.getChildAt(0);
    android.view.ViewGroup.LayoutParams params = child.getLayoutParams();
    content.removeView(child);
    androidx.coordinatorlayout.widget.CoordinatorLayout wrapper = new androidx.coordinatorlayout.widget.CoordinatorLayout(this);
    wrapper.setFitsSystemWindows(true);
    wrapper.setSystemUiVisibility(android.view.View.SYSTEM_UI_FLAG_LAYOUT_STABLE | android.view.View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN);
    child.setSystemUiVisibility(0);
    androidx.core.view.ViewCompat.setOnApplyWindowInsetsListener(wrapper, (view, insets) -> {
      androidx.core.graphics.Insets bars = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.systemBars());
      androidx.core.graphics.Insets nav = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.navigationBars());
      androidx.core.graphics.Insets ime = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.ime());
      int top = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.statusBars()).top + nav.top - bars.top;
      int bottom = Math.max(ime.bottom + nav.bottom - bars.bottom, 0);
      androidx.core.view.WindowInsetsCompat adjusted = new androidx.core.view.WindowInsetsCompat.Builder()
        .setInsets(androidx.core.view.WindowInsetsCompat.Type.systemBars() | androidx.core.view.WindowInsetsCompat.Type.ime(),
          androidx.core.graphics.Insets.of(bars.left, top, bars.right, bottom)).build();
      androidx.core.view.ViewCompat.onApplyWindowInsets(view, adjusted);
      return insets;
    });
    wrapper.addView(child, new androidx.coordinatorlayout.widget.CoordinatorLayout.LayoutParams(-1, -1));
    androidx.coordinatorlayout.widget.CoordinatorLayout stack = legacyParent();
    androidx.coordinatorlayout.widget.CoordinatorLayout root = legacyParent();
    stack.addView(wrapper, new androidx.coordinatorlayout.widget.CoordinatorLayout.LayoutParams(-1, -1));
    root.addView(stack, new androidx.coordinatorlayout.widget.CoordinatorLayout.LayoutParams(-1, -1));
    content.addView(root, params);
    getWindow().setStatusBarColor(android.graphics.Color.TRANSPARENT);
    getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_FORCE_NOT_FULLSCREEN);
    getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_FULLSCREEN);
    android.view.View decor = getWindow().getDecorView();
    decor.setOnApplyWindowInsetsListener((view, insets) -> {
      android.view.WindowInsets applied = view.onApplyWindowInsets(insets);
      return applied.replaceSystemWindowInsets(applied.getSystemWindowInsetLeft(), 0,
        applied.getSystemWindowInsetRight(), applied.getSystemWindowInsetBottom());
    });
    androidx.core.view.ViewCompat.requestApplyInsets(decor);
    getWindow().setFormat(android.graphics.PixelFormat.OPAQUE);
    suppressFlutterContainerHighlight(getWindow().getDecorView());
  }

  @Override
  public void onPostResume() {
    super.onPostResume();
    suppressFlutterContainerHighlight(getWindow().getDecorView());
    if (compatDelegate != null) compatDelegate.onPostResume();
    android.view.View decor = getWindow().getDecorView();
    decor.setSystemUiVisibility(decor.getSystemUiVisibility() &
      ~(android.view.View.SYSTEM_UI_FLAG_LAYOUT_STABLE | android.view.View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | android.view.View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION));
    com.muselo.app.flutter.WindowStatusBarPlugin statusPlugin =
        (com.muselo.app.flutter.WindowStatusBarPlugin) getFlutterEngine().getPlugins()
            .get(com.muselo.app.flutter.WindowStatusBarPlugin.class);
    statusPlugin.restoreCurrentState();
  }

  @Override
  public void onConfigurationChanged(@NonNull android.content.res.Configuration configuration) {
    super.onConfigurationChanged(configuration);
    if (compatDelegate != null) compatDelegate.onConfigurationChanged(configuration);
    android.view.View decor = getWindow().getDecorView();
    if (appearanceUpdate != null) decor.removeCallbacks(appearanceUpdate);
    appearanceUpdate = () -> {
      if (windowDestroyed) return;
      appearanceUpdate = null;
      boolean dark = (decor.getSystemUiVisibility() & android.view.View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR) != 0;
      new androidx.core.view.WindowInsetsControllerCompat(getWindow(), decor).setAppearanceLightStatusBars(dark);
      int flags = decor.getSystemUiVisibility();
      decor.setSystemUiVisibility(dark ? flags | android.view.View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
          : flags & ~android.view.View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR);
    };
    decor.post(appearanceUpdate);
  }

  @Override protected void onPostCreate(Bundle state) {
    super.onPostCreate(state);
    if (compatDelegate != null) compatDelegate.onPostCreate(state);
    compatSavedState = null;
  }
  @Override protected void onStart() {
    super.onStart();
    if (compatDelegate != null) compatDelegate.onStart();
  }
  @Override protected void onStop() {
    super.onStop();
    if (compatDelegate != null) compatDelegate.onStop();
  }
  @Override protected void onSaveInstanceState(@NonNull Bundle state) {
    super.onSaveInstanceState(state);
    if (compatDelegate != null) compatDelegate.onSaveInstanceState(state);
  }

  @Override
  protected void onDestroy() {
    windowDestroyed = true;
    com.muselo.app.flutter.AppStatePlugin.notifyActivityDestroyed(
        io.flutter.embedding.engine.FlutterEngineCache.getInstance().get(
            com.ryanheise.audioservice.AudioServicePlugin.getFlutterEngineId()), this);
    getSupportFragmentManager().unregisterFragmentLifecycleCallbacks(
        flutterHighlightViewCallbacks);
    if (appearanceUpdate != null) getWindow().getDecorView().removeCallbacks(appearanceUpdate);
    appearanceUpdate = null;
    if (compatDelegate != null) compatDelegate.onDestroy();
    compatDelegate = null;
    compatSavedState = null;
    super.onDestroy();
  }

  private void suppressFlutterContainerHighlight(android.view.View view) {
    if (android.os.Build.VERSION.SDK_INT < 26) return;
    if (view instanceof io.flutter.embedding.android.FlutterView) {
      view.setDefaultFocusHighlightEnabled(false);
    }
    if (view instanceof android.view.ViewGroup) {
      android.view.ViewGroup group = (android.view.ViewGroup) view;
      for (int index = 0; index < group.getChildCount(); index++) {
        suppressFlutterContainerHighlight(group.getChildAt(index));
      }
    }
  }

  private androidx.coordinatorlayout.widget.CoordinatorLayout legacyParent() {
    androidx.coordinatorlayout.widget.CoordinatorLayout parent = new androidx.coordinatorlayout.widget.CoordinatorLayout(this);
    parent.setFitsSystemWindows(true);
    androidx.core.view.ViewCompat.setOnApplyWindowInsetsListener(parent, (view, insets) -> insets);
    return parent;
  }

}
