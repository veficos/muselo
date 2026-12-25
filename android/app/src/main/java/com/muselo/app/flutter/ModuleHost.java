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
 * 每个 Flutter 引擎一份、供各 MethodChannel 原生模块共享的状态：应用 Context、当前 Activity、
 * Activity 结果分发，以及按序执行所有模块调用的单个工作线程。
 */
public final class ModuleHost {
  public interface ActivityResultListener {
    /** 已消费该结果时返回 true，之后的监听者不再收到。 */
    boolean onActivityResult(int requestCode, int resultCode, Intent data);
  }

  public final Context context;
  public final Handler main = new Handler(Looper.getMainLooper());
  private final ExecutorService worker = Executors.newSingleThreadExecutor();
  private final CopyOnWriteArrayList<ActivityResultListener> resultListeners = new CopyOnWriteArrayList<>();
  private final List<Runnable> activityWaiters = new ArrayList<>();
  private volatile Activity activity;
  private volatile boolean closed;

  // 桌面歌词窗口一旦显示过，就让播放服务在引擎生命周期内保持存活；仍在显示途中的请求也算在内。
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

  /** Activity 附加后在 worker 线程执行；已有 Activity 时立即入队。 */
  public void whenActivity(Runnable action) {
    synchronized (this) {
      if (activity == null) {
        activityWaiters.add(action);
        return;
      }
    }
    execute(action);
  }

  /** 在共享 worker 线程上按序执行；close 之后静默丢弃。 */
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

  /** 有 Activity 时走 startActivityForResult，否则以 NEW_TASK 从应用上下文启动（拿不到结果）。 */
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
