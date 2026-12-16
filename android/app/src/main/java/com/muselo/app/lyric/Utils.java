package com.muselo.app.lyric;

import android.os.Handler;

public class Utils {
  public static Object setTimeout(Handler handler, Runnable runnable, long delay) {
    return new TimeoutEvent(handler, runnable, delay);
  }
  public static void clearTimeout(Object timeoutEvent) {
    if (timeoutEvent instanceof TimeoutEvent) {
      ((TimeoutEvent) timeoutEvent).cancelTimeout();
    }
  }
  private static class TimeoutEvent {
    private final Handler handler;
    private final Runnable callback;
    private volatile Runnable runnable;

    private TimeoutEvent(Handler handler, Runnable task, long delay) {
      this.handler = handler;
      runnable = task;
      callback = () -> {
        Runnable pending = runnable;
        if (pending != null) pending.run();
      };
      handler.postDelayed(callback, delay);
    }

    private void cancelTimeout() {
      runnable = null;
      handler.removeCallbacks(callback);
    }
  }
}
