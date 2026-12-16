package com.rnfs;

import android.os.Handler;
import android.os.Looper;
import com.facebook.react.bridge.ReadableMap;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.io.File;
import java.io.FileNotFoundException;
import java.net.URL;
import java.util.HashMap;
import java.util.Map;

/** Engine-owned adapter for the unchanged RNFS 2.20.0 download algorithm. */
public final class FlutterDownloadPlugin implements FlutterPlugin {
  private final Handler main = new Handler(Looper.getMainLooper());
  private final Map<Integer, Downloader> downloads = new HashMap<>();
  private MethodChannel channel;

  @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
    channel = new MethodChannel(binding.getBinaryMessenger(), "com.muselo.app/download");
    channel.setMethodCallHandler(this::call);
  }

  @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
    channel.setMethodCallHandler(null);
    channel = null;
    for (Downloader downloader : downloads.values()) downloader.stop();
    downloads.clear();
  }

  private void call(MethodCall call, MethodChannel.Result result) {
    if (call.method.equals("stopDownload")) {
      Downloader downloader = downloads.get(((Number) call.argument("jobId")).intValue());
      if (downloader != null) downloader.stop();
      result.success(null);
      return;
    }
    if (!call.method.equals("downloadFile")) { result.notImplemented(); return; }
    final MethodChannel owner = channel;
    try {
      final int jobId = ((Number) call.argument("jobId")).intValue();
      final String target = call.argument("toFile");
      DownloadParams params = new DownloadParams();
      params.src = new URL((String) call.argument("fromUrl"));
      params.dest = new File(target);
      params.headers = new ReadableMap(call.argument("headers"));
      params.connectionTimeout = ((Number) call.argument("connectionTimeout")).intValue();
      params.readTimeout = ((Number) call.argument("readTimeout")).intValue();
      final Downloader downloader = new Downloader();
      params.onTaskCompleted = completed -> main.post(() -> {
        if (downloads.get(jobId) == downloader) downloads.remove(jobId);
        if (channel != owner) return;
        if (completed.exception != null) {
          reject(result, target, completed.exception);
        } else {
          result.success(completed.statusCode);
        }
      });
      if (Boolean.TRUE.equals(call.argument("hasProgressCallback"))) {
        params.onDownloadProgress = (total, received) -> {
          if (channel != owner) return;
          Map<String, Object> event = new HashMap<>();
          event.put("jobId", jobId);
          event.put("contentLength", total);
          event.put("bytesWritten", received);
          owner.invokeMethod("downloadProgress", event);
        };
      }
      downloads.put(jobId, downloader);
      downloader.execute(params);
    } catch (Exception error) {
      reject(result, call.argument("toFile"), error);
    }
  }

  private static void reject(MethodChannel.Result result, String path, Exception error) {
    // Mirrors RNFSManager.reject: ENOENT for missing files, else React Native PromiseImpl's EUNSPECIFIED default.
    if (error instanceof FileNotFoundException) {
      result.error("ENOENT", "ENOENT: no such file or directory, open '" + path + "'", null);
    } else {
      result.error("EUNSPECIFIED", error.getMessage() == null ? "Error not specified." : error.getMessage(), null);
    }
  }
}
