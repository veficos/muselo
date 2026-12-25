package com.muselo.app.flutter;

import io.flutter.embedding.engine.FlutterEngine;

/** main 在界面出现前初始化所需的通道，这些插件挂在缓存的 FlutterEngine 上，而不是某个 Activity。 */
public final class StartupPlugins {
  private StartupPlugins() {}

  public static void install(FlutterEngine engine) {
    NativeModulesPlugin.install(engine);
    AppStatePlugin.install(engine);
    FileSystemLocalePlugin.install(engine);
    if (!engine.getPlugins().has(SystemProxyPlugin.class)) {
      engine.getPlugins().add(new SystemProxyPlugin());
    }
  }
}
