package com.facebook.fbreact.specs;

import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;

/** Java ABI of RN 0.73.11's generated ToastAndroid spec, trimmed to the method Muselo calls. */
public abstract class NativeToastAndroidSpec extends ReactContextBaseJavaModule {
  public static final String NAME = "ToastAndroid";
  public NativeToastAndroidSpec(ReactApplicationContext context) { super(context); }
  @Override public String getName() { return NAME; }
  public abstract void showWithGravityAndOffset(String message, double duration,
      double gravity, double xOffset, double yOffset);
}
