package com.muselo.app.flutter;

import android.os.Handler;
import android.os.Looper;
import java.util.ArrayDeque;

/** One engine's producer-order FIFO for messages delivered to its Dart runtime. */
public final class NativeRuntimeMessageQueue implements AutoCloseable {
  private final Handler main = new Handler(Looper.getMainLooper());
  private static final class Entry {
    final long sequence;
    final Runnable send;
    Entry(long sequence, Runnable send) { this.sequence = sequence; this.send = send; }
  }
  private final ArrayDeque<Entry> messages = new ArrayDeque<>();
  private long nextSequence = 1;
  private long lastDeliveredSequence;
  private long deliveringSequence;
  private boolean closed;
  private boolean wakePosted;
  private boolean draining;

  public NativeRuntimeMessageQueue() { assertUiThread(); }

  private static void assertUiThread() {
    if (Looper.myLooper() != Looper.getMainLooper()) {
      throw new IllegalStateException("Runtime message delivery requires UI");
    }
  }

  public boolean emit(Runnable send) {
    final boolean ui = Looper.myLooper() == Looper.getMainLooper();
    synchronized (this) {
      if (closed) return false;
      messages.addLast(new Entry(nextSequence++, send));
      if (!ui && !wakePosted && !scheduleWakeLocked()) return false;
    }
    if (ui) drain();
    return true;
  }

  private boolean scheduleWakeLocked() {
    wakePosted = true;
    if (main.post(() -> {
      synchronized (NativeRuntimeMessageQueue.this) { wakePosted = false; }
      drain();
    })) return true;
    wakePosted = false;
    closed = true;
    messages.clear();
    return false;
  }

  private void drain() {
    assertUiThread();
    if (draining) return;
    draining = true;
    try {
      while (true) {
        final Entry next;
        synchronized (this) {
          if (closed || messages.isEmpty()) return;
          next = messages.removeFirst();
        }
        deliveringSequence = next.sequence;
        try {
          next.send.run();
          synchronized (this) { lastDeliveredSequence = next.sequence; }
        } finally {
          deliveringSequence = 0;
        }
      }
    } finally {
      draining = false;
      synchronized (this) {
        if (!closed && !messages.isEmpty() && !wakePosted) scheduleWakeLocked();
      }
    }
  }

  @Override public void close() {
    assertUiThread();
    synchronized (this) {
      closed = true;
      messages.clear();
    }
  }
}
