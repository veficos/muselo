package com.facebook.react.jstasks;

import android.os.Handler;
import android.os.Looper;
import com.facebook.react.bridge.ReactApplicationContext;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.WeakHashMap;
import java.util.concurrent.CopyOnWriteArraySet;

/**
 * Engine-owned task registry for the real audio-service registration task.
 *
 * This is the compatibility boundary read by the unchanged JavaTimerManager;
 * task execution and its successful completion belong to AudioServiceHeadlessTasks.
 * It does not emulate AppRegistry or infer tasks from playback or visibility.
 */
public final class HeadlessJsTaskContext {
  private static final Map<ReactApplicationContext, HeadlessJsTaskContext> INSTANCES =
      new WeakHashMap<>();

  public static synchronized HeadlessJsTaskContext getInstance(ReactApplicationContext context) {
    HeadlessJsTaskContext tasks = INSTANCES.get(context);
    if (tasks == null) {
      tasks = new HeadlessJsTaskContext();
      INSTANCES.put(context, tasks);
    }
    return tasks;
  }

  /** Called after the engine's module-queue invalidation has finished. */
  public static synchronized void release(
      ReactApplicationContext context, HeadlessJsTaskContext expected) {
    if (INSTANCES.get(context) == expected) INSTANCES.remove(context);
  }

  private final Map<Integer, Object> activeTasks = new LinkedHashMap<>();
  private final LinkedHashSet<Integer> pendingFinishTasks = new LinkedHashSet<>();
  private final Handler main = new Handler(Looper.getMainLooper());
  private final CopyOnWriteArraySet<HeadlessJsTaskEventListener> listeners =
      new CopyOnWriteArraySet<>();
  private int lastTaskId;
  private boolean closed;

  private HeadlessJsTaskContext() {}

  private static void assertUiThread() {
    if (Looper.myLooper() != Looper.getMainLooper()) {
      throw new IllegalStateException("Headless task transitions require the UI thread");
    }
  }

  public void addTaskEventListener(HeadlessJsTaskEventListener listener) {
    listeners.add(listener);
  }

  public void removeTaskEventListener(HeadlessJsTaskEventListener listener) {
    listeners.remove(listener);
  }

  public synchronized boolean hasActiveTasks() {
    return !activeTasks.isEmpty();
  }

  public synchronized boolean isTaskRunning(int taskId) {
    return activeTasks.containsKey(taskId);
  }

  public int startTask(Object serviceIdentity) {
    assertUiThread();
    if (serviceIdentity == null) throw new IllegalArgumentException("Service identity is required");
    final int taskId;
    synchronized (this) {
      if (closed) throw new IllegalStateException("Headless task registry is closed");
      taskId = ++lastTaskId;
      activeTasks.put(taskId, serviceIdentity);
    }
    for (HeadlessJsTaskEventListener listener : listeners) listener.onHeadlessJsTaskStart(taskId);
    return taskId;
  }

  /**
   * Consume completion on the caller's queue, then notify listeners on UI.
   * RN removes the active task on native_modules before posting its UI listener;
   * the timer manager deliberately retains its running-task flag until then.
   */
  public boolean finishTask(int taskId) {
    synchronized (this) {
      if (closed || activeTasks.remove(taskId) == null) return false;
      pendingFinishTasks.add(taskId);
      // Posting is asynchronous even when the caller is UI. Keep removal and
      // posting in one critical section, as RN's synchronized finishTask does.
      main.post(() -> notifyTaskFinished(taskId));
    }
    return true;
  }

  private void notifyTaskFinished(int taskId) {
    assertUiThread();
    synchronized (this) {
      // Close may already have claimed this notification. Never notify twice
      // or call external listeners while holding the registry monitor.
      if (closed || !pendingFinishTasks.remove(taskId)) return;
    }
    for (HeadlessJsTaskEventListener listener : listeners) listener.onHeadlessJsTaskFinish(taskId);
  }

  /** Engine destruction clears only real retained task IDs, never service onDestroy. */
  public void close() {
    assertUiThread();
    final ArrayList<Integer> tasks;
    synchronized (this) {
      if (closed) return;
      closed = true;
      // A module completion may have removed its task while its UI listener
      // is still queued. Close owns both groups before clearing listeners.
      tasks = new ArrayList<>(pendingFinishTasks);
      tasks.addAll(activeTasks.keySet());
      activeTasks.clear();
      pendingFinishTasks.clear();
    }
    for (int taskId : tasks) {
      for (HeadlessJsTaskEventListener listener : listeners) listener.onHeadlessJsTaskFinish(taskId);
    }
    listeners.clear();
  }
}
