package com.muselo.app.flutter;

import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactContextBaseJavaModule;
import com.facebook.react.bridge.ReactMethod;
import com.facebook.react.modules.intent.IntentModule;

/** Expose original generated-spec methods through the ordered native bridge. */
public final class AndroidIntentModule extends ReactContextBaseJavaModule {
  private final IntentModule delegate;
  public AndroidIntentModule(ReactApplicationContext context) {
    super(context);
    delegate = new IntentModule(context);
  }
  @Override public String getName() { return delegate.getName(); }
  @Override public void invalidate() { delegate.invalidate(); }
  @ReactMethod public void getInitialURL(Promise promise) { delegate.getInitialURL(promise); }
  @ReactMethod public void openURL(String url, Promise promise) { delegate.openURL(url, promise); }
  @ReactMethod public void canOpenURL(String url, Promise promise) { delegate.canOpenURL(url, promise); }
}
