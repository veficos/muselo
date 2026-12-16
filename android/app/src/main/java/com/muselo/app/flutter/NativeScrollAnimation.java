/* Scroll animation semantics from RN 0.73.11 ReactScrollView/Helper
 * (Meta Platforms, MIT). Full license: docs/licenses/react-native.txt. */
package com.muselo.app.flutter;

import android.animation.Animator;
import android.animation.AnimatorListenerAdapter;
import android.animation.ObjectAnimator;
import android.content.Context;
import android.util.Property;
import android.widget.OverScroller;

/** One UI-owned Android integer animator for a vertical ScrollView. */
public final class NativeScrollAnimation {
  private static int SMOOTH_SCROLL_DURATION = 250;
  private static boolean mSmoothScrollDurationInitialized = false;

  private static int getDefaultScrollAnimationDuration(Context context) {
    if (!mSmoothScrollDurationInitialized) {
      mSmoothScrollDurationInitialized = true;

      try {
        OverScrollerDurationGetter overScrollerDurationGetter =
            new OverScrollerDurationGetter(context);
        SMOOTH_SCROLL_DURATION = overScrollerDurationGetter.getScrollAnimationDuration();
      } catch (Throwable e) {
      }
    }

    return SMOOTH_SCROLL_DURATION;
  }

  private static class OverScrollerDurationGetter extends OverScroller {
    private int mScrollAnimationDuration = 250;

    OverScrollerDurationGetter(Context context) {
      super(context);
    }

    public int getScrollAnimationDuration() {
      super.startScroll(0, 0, 0, 0);

      return mScrollAnimationDuration;
    }

    @Override
    public void startScroll(int startX, int startY, int dx, int dy, int duration) {
      mScrollAnimationDuration = duration;
    }
  }


  private static final Property<NativeScrollAnimation, Integer> SCROLL_Y =
      new Property<NativeScrollAnimation, Integer>(Integer.class, "scrollY") {
        @Override public Integer get(NativeScrollAnimation target) {
          return target.owner.node.scrollY;
        }
        @Override public void set(NativeScrollAnimation target, Integer value) {
          if (!target.disposed) target.owner.node.scrollTo(target.owner.node.scrollX, value);
        }
      };
  private final NativeScrollViewState owner;
  private final Context context;
  private final ObjectAnimator animator;
  private boolean disposed;
  private long generation;
  private String terminalReason = "idle";

  NativeScrollAnimation(Context context, NativeScrollViewState owner) {
    this.context = context; this.owner = owner;
    animator = ObjectAnimator.ofInt(this, SCROLL_Y, 0, 0);
    animator.addListener(new AnimatorListenerAdapter() {
      @Override public void onAnimationStart(Animator animation) {
        terminalReason = "running";
        owner.animationChanged();
      }
      @Override public void onAnimationCancel(Animator animation) {
        terminalReason = "cancelled";
      }
      @Override public void onAnimationEnd(Animator animation) {
        if ("running".equals(terminalReason)) terminalReason = "finished";
        if (!disposed) owner.animationChanged();
      }
    });
  }

  void smoothScrollTo(int x, int y) {
    if (disposed) return;
    int currentX = owner.node.scrollX, currentY = owner.node.scrollY;
    if (currentX != x) start(currentX, x);
    if (currentY != y) start(currentY, y);
  }

  private void start(int from, int to) {
    animator.cancel();
    generation++;
    animator.setDuration(getDefaultScrollAnimationDuration(context));
    animator.setIntValues(from, to);
    animator.start();
  }

  void beginDrag() { if (!disposed) animator.cancel(); }
  boolean running() { return animator.isRunning(); }
  long generation() { return generation; }
  String terminalReason() { return terminalReason; }

  void dispose() {
    if (disposed) return;
    disposed = true;
    animator.cancel();
    animator.removeAllListeners();
    animator.removeAllUpdateListeners();
    animator.setTarget(null);
  }
}
