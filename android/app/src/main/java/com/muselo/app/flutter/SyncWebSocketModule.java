package com.muselo.app.flutter;

import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;
import com.facebook.react.bridge.ReactMethod;
import com.facebook.react.bridge.ReadableArray;
import com.facebook.react.bridge.ReadableMap;
import com.facebook.react.modules.websocket.WebSocketModule;

/** Exposes the original module through the existing ordered native module queue. */
public final class SyncWebSocketModule extends ReactContextBaseJavaModule {
  private final WebSocketModule delegate;
  public SyncWebSocketModule(ReactApplicationContext context) {
    super(context);
    delegate = new WebSocketModule(context);
  }
  @Override public String getName() { return "WebSocketModule"; }
  @Override public void invalidate() { delegate.invalidate(); }
  @ReactMethod public void connect(String url, ReadableArray protocols, ReadableMap options, double id) {
    delegate.connect(url, protocols, options, id);
  }
  @ReactMethod public void close(double code, String reason, double id) {
    delegate.close(code, reason, id);
  }
  @ReactMethod public void send(String text, double id) { delegate.send(text, id); }
}
