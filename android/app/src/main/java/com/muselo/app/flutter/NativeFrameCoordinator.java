/* ReactChoreographer queue order adapted from React Native 0.73.11 (Meta, MIT).
 * Full license: docs/licenses/react-native.txt. */
package com.muselo.app.flutter;

import android.view.Choreographer;
import java.util.ArrayDeque;

/** One UI-thread frame owns all phases; each phase snapshots its own length. */
public final class NativeFrameCoordinator {
  public static final int DISPATCH_UI = 1, TIMERS_EVENTS = 3;
  /** Production (NativeScrollChannel) delegates phase ownership to ReactChoreographer;
   * the Choreographer constructor and its local phase queues currently have no callers. */
  public interface FrameOwner {
    void post(int phase, Choreographer.FrameCallback callback);
    void remove(int phase, Choreographer.FrameCallback callback);
  }
  private final FrameOwner owner;
  private final Choreographer choreographer;
  private final ArrayDeque<Choreographer.FrameCallback>[] queues;
  private final Choreographer.FrameCallback dispatch = this::frame;
  private int total;
  private boolean posted;

  @SuppressWarnings("unchecked")
  public NativeFrameCoordinator(Choreographer choreographer) {
    owner = null;
    this.choreographer = choreographer;
    queues = new ArrayDeque[5];
    for (int i = 0; i < queues.length; i++) queues[i] = new ArrayDeque<>();
  }

  public NativeFrameCoordinator(FrameOwner owner) {
    if (owner == null) throw new NullPointerException("Frame owner");
    this.owner = owner;
    choreographer = null;
    queues = null;
  }

  public void post(int phase, Choreographer.FrameCallback callback) {
    if (owner != null) {
      owner.post(phase, callback);
      return;
    }
    synchronized (queues) {
      queues[phase].addLast(callback);
      total++;
      if (!posted) {
        choreographer.postFrameCallback(dispatch);
        posted = true;
      }
    }
  }

  public void remove(int phase, Choreographer.FrameCallback callback) {
    if (owner != null) {
      owner.remove(phase, callback);
      return;
    }
    synchronized (queues) {
      if (queues[phase].removeFirstOccurrence(callback)) {
        total--;
        removeIfEmpty();
      }
    }
  }

  private void removeIfEmpty() {
    if (total == 0 && posted) {
      choreographer.removeFrameCallback(dispatch);
      posted = false;
    }
  }

  private void frame(long time) {
    synchronized (queues) {
      posted = false;
      for (ArrayDeque<Choreographer.FrameCallback> queue : queues) {
        int count = queue.size();
        for (int i = 0; i < count; i++) {
          Choreographer.FrameCallback callback = queue.pollFirst();
          if (callback != null) {
            callback.doFrame(time);
            total--;
          }
        }
      }
      removeIfEmpty();
    }
  }
}
