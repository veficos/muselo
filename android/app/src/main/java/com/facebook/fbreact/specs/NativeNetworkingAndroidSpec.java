package com.facebook.fbreact.specs;

import com.facebook.react.bridge.*;

/** ABI of RN 0.73.11's generated NetworkingAndroid spec. */
public abstract class NativeNetworkingAndroidSpec extends ReactContextBaseJavaModule {
  public static final String NAME = "Networking";
  public NativeNetworkingAndroidSpec(ReactApplicationContext context) { super(context); }
  @Override public String getName() { return NAME; }
  public abstract void sendRequest(String method, String url, double id,
      ReadableArray headers, ReadableMap data, String responseType,
      boolean incremental, double timeout, boolean credentials);
  public abstract void abortRequest(double id);
}
