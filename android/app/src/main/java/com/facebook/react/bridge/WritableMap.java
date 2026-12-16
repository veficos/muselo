package com.facebook.react.bridge;

public class WritableMap extends ReadableMap {
  public void putString(String k, String v) { put(k, v); }
  public void putInt(String k, int v) { put(k, v); }
  public void putDouble(String k, double v) { put(k, v); }
  public void putBoolean(String k, boolean v) { put(k, v); }
  public void putArray(String k, WritableArray v) { put(k, v); }
}
