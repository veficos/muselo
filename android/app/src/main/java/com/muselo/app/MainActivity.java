package com.muselo.app;

import android.os.Bundle;

import androidx.annotation.NonNull;
import androidx.core.view.WindowCompat;

import com.ryanheise.audioservice.AudioServiceFragmentActivity;

import com.muselo.app.flutter.FileSystemLocalePlugin;
import io.flutter.embedding.engine.FlutterEngine;

/**
 * 对应原 RN MainActivity + MainApplication：在 configureFlutterEngine 中安装各引擎插件。
 * 原生模块由 NativeModulesPlugin（经 StartupPlugins 安装）以普通 MethodChannel 暴露给 Dart。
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
              }
            }
          };

  private Runnable appearanceUpdate;
  private boolean windowDestroyed;

  @Override
  public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
    super.configureFlutterEngine(flutterEngine);
    com.muselo.app.flutter.WindowStatusBarPlugin.install(flutterEngine);
    if (!flutterEngine.getPlugins().has(com.muselo.app.flutter.SystemProxyPlugin.class)) {
      flutterEngine.getPlugins().add(new com.muselo.app.flutter.SystemProxyPlugin());
    }
    FileSystemLocalePlugin.install(flutterEngine);
    com.muselo.app.flutter.StartupPlugins.install(flutterEngine);
  }

  @Override
  protected void onCreate(Bundle savedInstanceState) {
    getSupportFragmentManager().registerFragmentLifecycleCallbacks(
        flutterHighlightViewCallbacks, true);
    WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
    super.onCreate(savedInstanceState);
    android.view.ViewGroup content = findViewById(android.R.id.content);
    android.view.View child = content.getChildAt(0);
    android.view.ViewGroup.LayoutParams params = child.getLayoutParams();
    content.removeView(child);
    InsetFrame wrapper = new InsetFrame(this);
    wrapper.setSystemUiVisibility(android.view.View.SYSTEM_UI_FLAG_LAYOUT_STABLE | android.view.View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN);
    child.setSystemUiVisibility(0);
    androidx.core.view.ViewCompat.setOnApplyWindowInsetsListener(wrapper, (view, insets) -> {
      androidx.core.graphics.Insets bars = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.systemBars());
      androidx.core.graphics.Insets nav = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.navigationBars());
      androidx.core.graphics.Insets ime = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.ime());
      int top = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.statusBars()).top + nav.top - bars.top;
      int bottom = Math.max(ime.bottom + nav.bottom - bars.bottom, 0);
      wrapper.setLayoutInsets(bars.left, top, bars.right, bottom);
      return insets;
    });
    wrapper.addView(child, new android.widget.FrameLayout.LayoutParams(-1, -1));
    content.addView(wrapper, params);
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

  /**
   * Lays its child out inside the adjusted system-bar/IME insets (so the
   * Flutter view shrinks above the keyboard) while the child still receives
   * the window's original insets.
   */
  private static final class InsetFrame extends android.widget.FrameLayout {
    private final android.graphics.Rect layoutInsets = new android.graphics.Rect();

    InsetFrame(android.content.Context context) { super(context); }

    void setLayoutInsets(int left, int top, int right, int bottom) {
      if (layoutInsets.left == left && layoutInsets.top == top
          && layoutInsets.right == right && layoutInsets.bottom == bottom) return;
      layoutInsets.set(left, top, right, bottom);
      requestLayout();
    }

    @Override protected void onMeasure(int widthSpec, int heightSpec) {
      int width = MeasureSpec.getSize(widthSpec), height = MeasureSpec.getSize(heightSpec);
      setMeasuredDimension(width, height);
      int innerWidth = Math.max(0, width - layoutInsets.left - layoutInsets.right);
      int innerHeight = Math.max(0, height - layoutInsets.top - layoutInsets.bottom);
      for (int i = 0; i < getChildCount(); i++) {
        getChildAt(i).measure(MeasureSpec.makeMeasureSpec(innerWidth, MeasureSpec.EXACTLY),
            MeasureSpec.makeMeasureSpec(innerHeight, MeasureSpec.EXACTLY));
      }
    }

    @Override protected void onLayout(boolean changed, int l, int t, int r, int b) {
      for (int i = 0; i < getChildCount(); i++) {
        android.view.View child = getChildAt(i);
        child.layout(layoutInsets.left, layoutInsets.top,
            layoutInsets.left + child.getMeasuredWidth(), layoutInsets.top + child.getMeasuredHeight());
      }
    }
  }

}
