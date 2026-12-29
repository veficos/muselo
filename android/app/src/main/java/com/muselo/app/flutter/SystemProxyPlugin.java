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
 * 通道 com.muselo.app/systemProxy：读出 java.net.ProxySelector.getDefault() 所依据的系统属性
 * （原应用里 OkHttp、HttpURLConnection 走的就是它），让 dart:io 客户端选用同一个代理。
 * 系统代理变化时主动推送 "changed"。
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
    // Android 13+ 动态注册广播必须声明 exported 与否。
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
