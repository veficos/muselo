package com.facebook.fbreact.specs;

import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;

/** Java ABI of the RN 0.73.11 IntentModule methods Muselo calls. */
public abstract class NativeIntentAndroidSpec extends ReactContextBaseJavaModule {
  public static final String NAME = "IntentAndroid";
  public NativeIntentAndroidSpec(ReactApplicationContext context) { super(context); }
  @Override public String getName() { return NAME; }
  public abstract void getInitialURL(Promise promise);
  public abstract void openURL(String url, Promise promise);
  public abstract void canOpenURL(String url, Promise promise);
}
