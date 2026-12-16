package com.muselo.app.flutter;

import androidx.annotation.NonNull;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.plugins.FlutterPlugin;

/** Non-picker file IO and Unicode work follow the engine, not its Activity. */
public final class FileSystemLocalePlugin implements FlutterPlugin {
  private FileSystemChannel fileSystem;
  private LocaleChannel locale;

  public static void install(FlutterEngine engine) {
    if (engine.getPlugins().has(FileSystemLocalePlugin.class)) return;
    try {
      engine.getPlugins().add(new FileSystemLocalePlugin());
    } catch (RuntimeException | Error failure) {
      try {
        engine.getPlugins().remove(FileSystemLocalePlugin.class);
      } catch (RuntimeException | Error cleanup) {
        failure.addSuppressed(cleanup);
      }
      throw failure;
    }
  }

  @Override public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    if (fileSystem != null || locale != null) throw new IllegalStateException("Utility channels already attached");
    try {
      fileSystem = new FileSystemChannel(binding.getApplicationContext(), binding.getBinaryMessenger());
      locale = new LocaleChannel(binding.getBinaryMessenger());
    } catch (RuntimeException | Error failure) {
      onDetachedFromEngine(binding);
      throw failure;
    }
  }

  @Override public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    if (fileSystem != null) {
      fileSystem.close();
      fileSystem = null;
    }
    if (locale != null) {
      locale.close();
      locale = null;
    }
  }
}
