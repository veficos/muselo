/*
 * Paper event scheduling/coalescing adapted from React Native 0.73.11
 * EventDispatcherImpl and Event (Meta Platforms, Inc., MIT).
 * Full license: docs/licenses/react-native.txt and the bundled RN license.
 */
package com.muselo.app.flutter;

import com.facebook.react.bridge.LifecycleEventListener;
import com.facebook.react.bridge.ReactApplicationContext;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;

/** Native owner of Paper staging, frame transfer and JS batch boundaries. */
public final class NativeScrollDispatcher implements LifecycleEventListener {
  public interface Scheduler {
    boolean isOnUi();
    void postUi(Runnable callback);
    void postFrame(Runnable callback);
    void postJs(Runnable callback);
  }

  public static final class Event {
    public final int target;
    public final String name;
    public final long timestamp;
    public final short key;
    public final boolean canCoalesce;
    public final Object data;
    private final Runnable onDispose;
    private boolean initialized = true;

    public Event(int target, String name, long timestamp, short key,
                 boolean canCoalesce, Object data, Runnable onDispose) {
      this.target = target;
      this.name = name;
      this.timestamp = timestamp;
      this.key = key;
      this.canCoalesce = canCoalesce;
      this.data = data;
      this.onDispose = onDispose;
    }

    public void dispose() {
      initialized = false;
      if (onDispose != null) onDispose.run();
    }
  }

  private final ReactApplicationContext context;
  private final Scheduler scheduler;
  private final Consumer<Event> emitter;
  private final Object stagingLock = new Object(), dispatchLock = new Object();
  private final List<Event> staged = new ArrayList<>(), queued = new ArrayList<>();
  private final Map<Long, Integer> cookies = new HashMap<>();
  private final Map<String, Short> eventTypes = new HashMap<>();
  private short nextType;
  private volatile boolean posted, stopped, scheduled;

  public NativeScrollDispatcher(ReactApplicationContext context, Scheduler scheduler,
                                Consumer<Event> emitter) {
    this.context = context;
    this.scheduler = scheduler;
    this.emitter = emitter;
    context.addLifecycleEventListener(this);
  }

  public void dispatch(Event event) {
    if (!event.initialized) throw new IllegalStateException("Dispatched event hasn't been initialized");
    synchronized (stagingLock) { staged.add(event); }
    dispatchAllEvents();
  }

  public void dispatchAllEvents() {
    if (posted) return;
    if (scheduler.isOnUi()) maybePost();
    else scheduler.postUi(this::maybePost);
  }

  private void maybePost() {
    if (posted) return;
    posted = true;
    scheduler.postFrame(this::frame);
  }

  @Override public void onHostResume() { dispatchAllEvents(); }
  @Override public void onHostPause() { stop(); }
  @Override public void onHostDestroy() { stop(); }

  private void stop() {
    if (!scheduler.isOnUi()) throw new IllegalStateException("Expected the UI queue");
    stopped = true;
  }

  public void onCatalystInstanceDestroyed() {
    scheduler.postUi(this::stop);
  }

  /** Remove engine ownership without discarding tasks that already own us. */
  public void detach() {
    context.removeLifecycleEventListener(this);
    onCatalystInstanceDestroyed();
  }

  public boolean hasWork() {
    synchronized (stagingLock) {
      synchronized (dispatchLock) { return !staged.isEmpty() || !queued.isEmpty() || scheduled; }
    }
  }

  private long cookie(Event event) {
    Short type = eventTypes.get(event.name);
    if (type == null) {
      type = nextType++;
      eventTypes.put(event.name, type);
    }
    return event.target | (((long) type) & 0xffff) << 32
        | (((long) event.key) & 0xffff) << 48;
  }

  private void frame() {
    if (!scheduler.isOnUi()) throw new IllegalStateException("Expected the UI queue");
    if (stopped) posted = false;
    else scheduler.postFrame(this::frame);
    synchronized (stagingLock) {
      synchronized (dispatchLock) {
        for (Event event : staged) {
          if (!event.canCoalesce) {
            queued.add(event);
            continue;
          }
          long cookie = cookie(event);
          Integer index = cookies.get(cookie);
          if (index == null) {
            cookies.put(cookie, queued.size());
            queued.add(event);
          } else {
            Event previous = queued.get(index);
            if (event.timestamp >= previous.timestamp) {
              cookies.put(cookie, queued.size());
              queued.set(index, null);
              queued.add(event);
              previous.dispose();
            } else event.dispose();
          }
        }
      }
      staged.clear();
    }
    if (!scheduled) {
      scheduled = true;
      scheduler.postJs(this::dispatchBatch);
    }
  }

  private void dispatchBatch() {
    scheduled = false;
    synchronized (dispatchLock) {
      if (!queued.isEmpty()) {
        queued.sort((left, right) -> {
          if (left == null) return right == null ? 0 : -1;
          if (right == null) return 1;
          long difference = left.timestamp - right.timestamp;
          return difference == 0 ? 0 : difference < 0 ? -1 : 1;
        });
        for (int index = 0; index < queued.size(); index++) {
          Event event = queued.get(index);
          if (event == null) continue;
          emitter.accept(event);
          event.dispose();
        }
        queued.clear();
        cookies.clear();
      }
    }
  }
}
