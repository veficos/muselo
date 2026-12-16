/* Scroll event semantics from RN 0.73.11 ReactScrollViewHelper and ScrollEvent
 * (Meta Platforms, MIT). Full license: docs/licenses/react-native.txt. */
package com.muselo.app.flutter;

import android.os.SystemClock;
import com.facebook.react.views.scroll.OnScrollDispatchHelper;
import java.util.function.Consumer;

/** One scroll instance owns its duplicate filter and both native clocks. */
public final class NativeScrollEventState {
  public interface Listener { void onScroll(String name, float x, float y); }
  public static final class Emission {
    public final String name;
    public final long timestamp;
    public final int[] pixels;
    public final float velocityX, velocityY;
    Emission(String name, long timestamp, int[] pixels, float velocityX, float velocityY) {
      this.name = name; this.timestamp = timestamp; this.pixels = pixels.clone();
      this.velocityX = velocityX; this.velocityY = velocityY;
    }
  }
  private final OnScrollDispatchHelper helper = new OnScrollDispatchHelper();
  private final Listener listener;
  private final Consumer<Emission> emitter;
  private int[] pixels = new int[6];
  private int throttle = 50;
  private boolean hasContent = true, hasDispatcher = true;
  private long lastDispatch;

  public NativeScrollEventState(Listener listener, Consumer<Emission> emitter) {
    this.listener = listener; this.emitter = emitter;
  }

  /** Caller serializes configuration and the corresponding native notification. */
  public void configure(int[] pixels, int throttle, boolean hasContent, boolean hasDispatcher) {
    if (pixels.length != 6) throw new IllegalArgumentException("Scroll pixel fields");
    this.pixels = pixels.clone(); this.throttle = throttle;
    this.hasContent = hasContent; this.hasDispatcher = hasDispatcher;
  }

  public void notifyScroll() {
    notifyScroll(() -> {});
  }

  /** ReactScrollView updates clipping after its helper accepts the change,
   * before event throttling/content/dispatcher checks. The view owner uses
   * this hook so clipping and emission share one helper and one uptime read.
   * The owner marks itself actively scrolling before calling this method. */
  public void notifyScroll(Runnable acceptedChange) {
    if (helper.onScrollChanged(pixels[0], pixels[1])) {
      acceptedChange.run();
      emit("topScroll", helper.getXFlingVelocity(), helper.getYFlingVelocity());
    }
  }

  public void emit(String name, float velocityX, float velocityY) {
    long now = System.currentTimeMillis();
    if (throttle >= Math.max(17, now - lastDispatch) || !hasContent) return;
    listener.onScroll(name, velocityX, velocityY);
    if (!hasDispatcher) return;
    emitter.accept(new Emission(name, SystemClock.uptimeMillis(), pixels, velocityX, velocityY));
    lastDispatch = now;
  }

  public float velocityX() { return helper.getXFlingVelocity(); }
  public float velocityY() { return helper.getYFlingVelocity(); }
  public long lastDispatch() { return lastDispatch; }
}
