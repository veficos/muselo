package com.muselo.app.flutter;

import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.os.Message;
import android.os.Process;
import android.util.Log;

/** The shared RN native_modules Looper, including its exception boundary. */
public final class NativeModuleQueue implements AutoCloseable {
  private final HandlerThread thread;
  private final Looper looper;
  private final Handler handler;
  private volatile boolean finished;

  public NativeModuleQueue() {
    thread = new HandlerThread("mqt_native_modules", Process.THREAD_PRIORITY_DISPLAY);
    thread.start();
    looper = thread.getLooper();
    handler = new Handler(looper) {
      @Override public void dispatchMessage(Message message) {
        try {
          super.dispatchMessage(message);
        } catch (NullPointerException error) {
          Log.e("ReactNative", "Caught NullPointerException in native module queue", error);
        }
      }
    };
  }

  public boolean execute(Runnable action) {
    if (finished) return false;
    return handler.post(action);
  }

  @Override public void close() {
    finished = true;
    looper.quit();
    if (Thread.currentThread() != thread) {
      try {
        thread.join();
      } catch (InterruptedException error) {
        throw new RuntimeException("Got interrupted waiting to join thread native_modules");
      }
    }
  }
}
