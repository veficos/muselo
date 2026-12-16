package com.muselo.app.flutter;

import io.flutter.embedding.engine.FlutterEngine;

/** Channels used by main's pre-UI initialization belong to the cached engine. */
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
