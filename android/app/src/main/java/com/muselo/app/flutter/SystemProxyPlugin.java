package com.muselo.app.flutter;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.net.Proxy;
import android.os.Build;
import androidx.annotation.NonNull;
import java.util.HashMap;
import java.util.Map;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;

/**
 * Exposes the system properties that java.net.ProxySelector.getDefault() (used
 * by OkHttp and HttpURLConnection in the original app) reads, so dart:io
 * clients select the same proxy.
 */
public final class SystemProxyPlugin implements FlutterPlugin {
  private static final String[] KEYS = {
    "http.proxyHost", "http.proxyPort", "http.nonProxyHosts",
    "https.proxyHost", "https.proxyPort", "https.nonProxyHosts",
  };
  private MethodChannel channel;
  private Context context;
  private final BroadcastReceiver receiver = new BroadcastReceiver() {
    @Override
    public void onReceive(Context c, Intent intent) {
      if (channel != null) channel.invokeMethod("changed", snapshot());
    }
  };

  static Map<String, String> snapshot() {
    Map<String, String> map = new HashMap<>();
    for (String key : KEYS) map.put(key, System.getProperty(key));
    return map;
  }

  @Override
  public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
    context = binding.getApplicationContext();
    channel = new MethodChannel(binding.getBinaryMessenger(), "com.muselo.app/systemProxy");
    channel.setMethodCallHandler((call, result) -> {
      if ("get".equals(call.method)) result.success(snapshot());
      else result.notImplemented();
    });
    IntentFilter filter = new IntentFilter(Proxy.PROXY_CHANGE_ACTION);
    if (Build.VERSION.SDK_INT >= 33) context.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED);
    else context.registerReceiver(receiver, filter);
  }

  @Override
  public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
    try { context.unregisterReceiver(receiver); } catch (IllegalArgumentException ignored) {}
    channel.setMethodCallHandler(null);
    channel = null;
  }
}
