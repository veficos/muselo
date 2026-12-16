package com.facebook.fbreact.specs;

import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;
import com.facebook.react.bridge.ReadableArray;
import com.facebook.react.bridge.ReadableMap;

/** Java ABI of the RN 0.73.11 WebSocketModule methods Muselo calls. */
public abstract class NativeWebSocketModuleSpec extends ReactContextBaseJavaModule {
  public static final String NAME = "WebSocketModule";
  public NativeWebSocketModuleSpec(ReactApplicationContext context) { super(context); }
  @Override public String getName() { return NAME; }
  public abstract void connect(String url, ReadableArray protocols, ReadableMap options, double id);
  public abstract void close(double code, String reason, double id);
  public abstract void send(String text, double id);
}
