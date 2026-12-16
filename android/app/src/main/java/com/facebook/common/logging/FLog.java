package com.facebook.common.logging;

/** Logging surface used by the original WebSocket module. */
public final class FLog {
  private FLog() {}
  public static void w(String tag, String message) { android.util.Log.w(tag, message); }
  public static void w(Class<?> tag, String message) { w(tag.getSimpleName(), message); }
  public static void e(String tag, String message) { android.util.Log.e(tag, message); }
  public static void e(String tag, String message, Throwable error) {
    android.util.Log.e(tag, message, error);
  }
}
