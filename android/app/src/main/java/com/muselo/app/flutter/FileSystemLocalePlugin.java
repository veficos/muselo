package com.muselo.app.flutter;

import androidx.annotation.NonNull;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.plugins.FlutterPlugin;

/**
 * 注册 [FileSystemChannel] 与 [LocaleChannel]。非选择器类的文件 IO 和 Unicode 排序跟随
 * FlutterEngine 的生命周期，而不是 Activity。
 */
public final class FileSystemLocalePlugin implements FlutterPlugin {
  private FileSystemChannel fileSystem;
  private LocaleChannel locale;

  /** 安装到引擎；若注册过程中失败，会回滚已添加的插件后再抛出原异常。 */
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
