package com.facebook.react.bridge;

public class WritableArray extends ReadableArray {
  public void pushNull() { add(null); }
  public void pushString(String v) { add(v); }
  public void pushInt(int v) { add(v); }
  public void pushBoolean(boolean v) { add(v); }
  public void pushMap(WritableMap v) { add(v); }
}
