package com.muselo.app.flutter;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.os.Handler;
import android.os.Looper;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Per-engine state shared by the plain MethodChannel modules: the application
 * context, the current Activity, activity results and one worker thread that
 * runs every module call in order.
 */
public final class ModuleHost {
  public interface ActivityResultListener {
    /** Returns true when the result was consumed. */
    boolean onActivityResult(int requestCode, int resultCode, Intent data);
  }

  public final Context context;
  public final Handler main = new Handler(Looper.getMainLooper());
  private final ExecutorService worker = Executors.newSingleThreadExecutor();
  private final CopyOnWriteArrayList<ActivityResultListener> resultListeners = new CopyOnWriteArrayList<>();
  private final List<Runnable> activityWaiters = new ArrayList<>();
  private volatile Activity activity;
  private volatile boolean closed;

  // A shown desktop lyric window keeps the playback service alive for the
  // engine's lifetime; a show still in flight counts as well.
  private boolean desktopLyricStarted;
  private int pendingDesktopLyricShows;

  public ModuleHost(Context context) {
    this.context = context.getApplicationContext();
  }

  public Activity getActivity() { return activity; }

  void setActivity(Activity value) {
    List<Runnable> waiters;
    synchronized (this) {
      activity = value;
      if (value == null || activityWaiters.isEmpty()) return;
      waiters = new ArrayList<>(activityWaiters);
      activityWaiters.clear();
    }
    for (Runnable waiter : waiters) execute(waiter);
  }

  /** Runs on the worker once an Activity is attached (immediately when one already is). */
  public void whenActivity(Runnable action) {
    synchronized (this) {
      if (activity == null) {
        activityWaiters.add(action);
        return;
      }
    }
    execute(action);
  }

  public void execute(Runnable action) {
    if (!closed) worker.execute(action);
  }

  public void addActivityResultListener(ActivityResultListener listener) { resultListeners.add(listener); }
  public void removeActivityResultListener(ActivityResultListener listener) { resultListeners.remove(listener); }

  boolean dispatchActivityResult(int requestCode, int resultCode, Intent data) {
    for (ActivityResultListener listener : resultListeners) {
      if (listener.onActivityResult(requestCode, resultCode, data)) return true;
    }
    return false;
  }

  public void startActivityForResult(Intent intent, int requestCode) {
    Activity current = activity;
    if (current != null) {
      current.startActivityForResult(intent, requestCode);
    } else {
      intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
      context.startActivity(intent);
    }
  }

  public synchronized void beginDesktopLyricShow() { if (!closed) pendingDesktopLyricShows++; }
  public synchronized void finishDesktopLyricShow() { if (pendingDesktopLyricShows > 0) pendingDesktopLyricShows--; }
  public synchronized void markDesktopLyricSessionStarted() { if (!closed) desktopLyricStarted = true; }
  public synchronized boolean hasDesktopLyricSession() {
    return !closed && (desktopLyricStarted || pendingDesktopLyricShows > 0);
  }

  void close() {
    synchronized (this) {
      closed = true;
      desktopLyricStarted = false;
      pendingDesktopLyricShows = 0;
      activityWaiters.clear();
    }
    resultListeners.clear();
    worker.shutdown();
  }
}
