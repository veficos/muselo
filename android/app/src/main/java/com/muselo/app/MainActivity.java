package com.muselo.app;

import android.os.Bundle;

import androidx.annotation.NonNull;
import androidx.core.view.WindowCompat;

import com.ryanheise.audioservice.AudioServiceFragmentActivity;

import com.muselo.app.flutter.FileSystemLocalePlugin;
import io.flutter.embedding.engine.FlutterEngine;

/**
 * 应用唯一的 Activity：在 configureFlutterEngine 中安装各引擎插件。
 * 原生模块由 NativeModulesPlugin（经 StartupPlugins 安装）以普通 MethodChannel 暴露给 Dart。
 */
public class MainActivity extends AudioServiceFragmentActivity {

  // Android 8+ 会给获得焦点的 FlutterView 画默认焦点高亮框，在 FlutterFragment 视图创建时关掉。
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
    // 边到边布局：用 InsetFrame 包住 Flutter 视图，自己按 system bar / IME inset 排版。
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
      // 顶部用状态栏高度（再修正导航栏在顶部的情况）；底部只在键盘高于导航栏时让出差值，让 Flutter 视图缩到键盘上方。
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
    // 吃掉顶部 inset，避免系统再为状态栏额外留白。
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
    // 清掉沉浸布局标志，状态栏样式交给 WindowStatusBarPlugin 按记录的状态恢复。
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
    // 配置变化（如深浅色切换）后系统可能重置状态栏外观，下一帧按当前 LIGHT_STATUS_BAR 标志重新同步。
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

  /** 在调整后的 system bar / IME inset 内排版子视图（使 Flutter 视图缩到键盘上方），同时子视图仍收到窗口原始 inset。 */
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
