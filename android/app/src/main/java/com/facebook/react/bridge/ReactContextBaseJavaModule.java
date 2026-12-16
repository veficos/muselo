package com.facebook.react.bridge;

public abstract class ReactContextBaseJavaModule {
  private final ReactApplicationContext reactContext;
  public ReactContextBaseJavaModule(ReactApplicationContext reactContext) { this.reactContext = reactContext; }
  public final ReactApplicationContext getReactApplicationContext() { return reactContext; }
  public final android.app.Activity getCurrentActivity() { return reactContext.getCurrentActivity(); }
  public abstract String getName();
  public final ReactApplicationContext getReactApplicationContextIfActiveOrWarn() {
    return reactContext.hasActiveReactInstance() ? reactContext : null;
  }
  public void initialize() {}
  public void invalidate() {}
}
