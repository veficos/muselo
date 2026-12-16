package com.muselo.app.flutter;

import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;
import com.facebook.react.bridge.ReactMethod;
import com.facebook.react.modules.toast.ToastModule;

/** Makes the original spec's methods visible to FlutterBridge's declared-method scan. */
public final class AndroidToastModule extends ReactContextBaseJavaModule {
  private final ToastModule delegate;
  public AndroidToastModule(ReactApplicationContext context) {
    super(context);
    delegate = new ToastModule(context);
  }
  @Override public String getName() { return delegate.getName(); }
  @ReactMethod public void showWithGravityAndOffset(String message, double duration,
      double gravity, double xOffset, double yOffset) {
    delegate.showWithGravityAndOffset(message, duration, gravity, xOffset, yOffset);
  }
}
