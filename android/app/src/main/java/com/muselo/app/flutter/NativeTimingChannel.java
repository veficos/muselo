package com.muselo.app.flutter;

import android.os.Handler;
import android.os.Looper;
import com.facebook.react.bridge.LifecycleEventListener;
import com.facebook.react.bridge.NativeArgumentsParseException;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.WritableArray;
import com.facebook.react.jstasks.HeadlessJsTaskContext;
import com.facebook.react.jstasks.HeadlessJsTaskEventListener;
import com.facebook.react.modules.core.JavaScriptTimerExecutor;
import com.facebook.react.modules.core.JavaTimerManager;
import com.facebook.react.modules.core.ReactChoreographer;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMethodCodec;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** Engine adapter around the unchanged RN 0.73.11 native timer/frame owner. */
public final class NativeTimingChannel
    implements LifecycleEventListener, HeadlessJsTaskEventListener, AutoCloseable {
  private final Handler main = new Handler(Looper.getMainLooper());
  private final ReactApplicationContext context;
  private final NativeModuleQueue queue;
  private final MethodChannel channel;
  private final HeadlessJsTaskContext tasks;
  private final JavaTimerManager manager;
  private final NativeRuntimeMessageQueue runtimeMessages;
  private final boolean ownsRuntimeMessages;
  private final Object admission = new Object();
  private final List<PendingReply> pendingReplies = new ArrayList<>();
  private final Set<Integer> pendingFinishes = new HashSet<>();
  private volatile boolean closed;
  private boolean invalidated;

  private final class PendingReply {
    private final MethodChannel.Result result;

    PendingReply(MethodChannel.Result result) { this.result = result; }

    void success() {
      assertUiThread();
      boolean owned;
      synchronized (admission) { owned = pendingReplies.remove(this); }
      if (owned) result.success(null);
    }

    void rejectClosed() {
      assertUiThread();
      boolean owned;
      synchronized (admission) { owned = pendingReplies.remove(this); }
      if (owned) {
        result.error("timing_closed", "The timing engine is closed", null);
      }
    }
  }

  public NativeTimingChannel(
      BinaryMessenger messenger, ReactApplicationContext context, NativeModuleQueue queue) {
    this(messenger, context, queue, new NativeRuntimeMessageQueue(), true);
  }

  public NativeTimingChannel(BinaryMessenger messenger, ReactApplicationContext context,
      NativeModuleQueue queue, NativeRuntimeMessageQueue runtimeMessages) {
    this(messenger, context, queue, runtimeMessages, false);
  }

  private NativeTimingChannel(BinaryMessenger messenger, ReactApplicationContext context,
      NativeModuleQueue queue, NativeRuntimeMessageQueue runtimeMessages, boolean ownsRuntimeMessages) {
    assertUiThread();
    this.context = context;
    this.queue = queue;
    this.runtimeMessages = runtimeMessages;
    this.ownsRuntimeMessages = ownsRuntimeMessages;
    channel = new MethodChannel(messenger, "com.muselo.app/timing",
        StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue());
    ReactChoreographer.initialize();
    tasks = HeadlessJsTaskContext.getInstance(context);
    manager = new JavaTimerManager(context, new JavaScriptTimerExecutor() {
      @Override public void callTimers(WritableArray timerIDs) {
        final List<Object> batch = new ArrayList<>(timerIDs);
        runtimeMessages.emit(() -> {
          if (!closed && context.hasActiveReactInstance()) channel.invokeMethod("callTimers", batch);
        });
      }
    }, ReactChoreographer.getInstance());
    context.addLifecycleEventListener(this);
    tasks.addTaskEventListener(this);
    channel.setMethodCallHandler(this::onMethodCall);
  }

  private static void assertUiThread() {
    if (Looper.myLooper() != Looper.getMainLooper()) {
      throw new IllegalStateException("Timing lifecycle requires the UI thread");
    }
  }

  private void onMethodCall(MethodCall call, MethodChannel.Result result) {
    if (!"createTimer".equals(call.method) && !"deleteTimer".equals(call.method)
        && !"finishHeadlessTask".equals(call.method)) {
      result.notImplemented();
      return;
    }
    final Object arguments = call.arguments instanceof List
        ? new ArrayList<>((List<?>) call.arguments) : call.arguments;
    final PendingReply reply = new PendingReply(result);
    final boolean accepted;
    final boolean alreadyClosed;
    synchronized (admission) {
      alreadyClosed = closed;
      if (!alreadyClosed) pendingReplies.add(reply);
      accepted = !alreadyClosed && queue.execute(() -> {
        if (closed) return;
        final int expected = "createTimer".equals(call.method) ? 4 : 1;
        if (!(arguments instanceof List) || ((List<?>) arguments).size() != expected) {
          throw new NativeArgumentsParseException("timing." + call.method
              + " requires an ordered list of " + expected + " arguments");
        }
        List<?> values = (List<?>) arguments;
        final int id = (int) number(values, 0, call.method);
        if ("finishHeadlessTask".equals(call.method)) {
          tasks.finishTask(id);
        } else if ("createTimer".equals(call.method)) {
          final int duration = (int) number(values, 1, call.method);
          final double schedulingTime = number(values, 2, call.method);
          if (!(values.get(3) instanceof Boolean)) {
            throw new NativeArgumentsParseException("timing.createTimer argument 3 must be boolean");
          }
          manager.createAndMaybeCallTimer(id, duration, schedulingTime, (Boolean) values.get(3));
        } else {
          manager.deleteTimer(id);
        }
        main.post(reply::success);
      });
    }
    if (alreadyClosed) {
      result.error("timing_closed", "The timing engine is closed", null);
      return;
    }
    if (!accepted) {
      main.post(reply::rejectClosed);
    }
  }

  private static double number(List<?> values, int index, String method) {
    Object value = values.get(index);
    if (!(value instanceof Number)) {
      throw new NativeArgumentsParseException("timing." + method
          + " argument " + index + " must be numeric");
    }
    return ((Number) value).doubleValue();
  }

  public int startHeadlessTask(Object serviceIdentity) {
    assertUiThread();
    if (closed) throw new IllegalStateException("The timing engine is closed");
    return tasks.startTask(serviceIdentity);
  }

  /**
   * Accept one completion request for a running task. True means queued, not
   * already removed: native_modules consumes completion before UI is notified.
   */
  public boolean finishHeadlessTask(int taskId) {
    assertUiThread();
    synchronized (admission) {
      if (closed || !tasks.isTaskRunning(taskId) || !pendingFinishes.add(taskId)) return false;
      if (!queue.execute(() -> {
        if (!closed) tasks.finishTask(taskId);
      })) {
        pendingFinishes.remove(taskId);
        return false;
      }
      return true;
    }
  }

  @Override public void onHostResume() { if (!closed) manager.onHostResume(); }
  @Override public void onHostPause() { if (!closed) manager.onHostPause(); }
  @Override public void onHostDestroy() { if (!closed) manager.onHostDestroy(); }
  @Override public void onHeadlessJsTaskStart(int taskId) { manager.onHeadlessJsTaskStart(taskId); }
  @Override public void onHeadlessJsTaskFinish(int taskId) {
    assertUiThread();
    synchronized (admission) { pendingFinishes.remove(taskId); }
    manager.onHeadlessJsTaskFinish(taskId);
  }

  /** Runs on the platform thread before engine listeners and queues are removed. */
  @Override public void close() {
    assertUiThread();
    final List<PendingReply> replies;
    synchronized (admission) {
      if (closed) return;
      closed = true;
      replies = new ArrayList<>(pendingReplies);
      pendingFinishes.clear();
    }
    channel.setMethodCallHandler(null);
    context.removeLifecycleEventListener(this);
    manager.onHostPause();
    tasks.close();
    tasks.removeTaskEventListener(this);
    for (PendingReply reply : replies) reply.rejectClosed();
    if (ownsRuntimeMessages) runtimeMessages.close();
  }

  /** Runs on the existing module queue, after close and before queue shutdown. */
  public void invalidate() {
    if (!closed) throw new IllegalStateException("Close timing before module invalidation");
    if (invalidated) return;
    invalidated = true;
    manager.onInstanceDestroy();
    HeadlessJsTaskContext.release(context, tasks);
  }
}
