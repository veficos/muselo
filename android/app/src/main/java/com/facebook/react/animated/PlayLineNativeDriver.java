package com.facebook.react.animated;

import com.facebook.react.bridge.ReadableMap;

/** Scalar-only access to the unchanged RN frame driver, without reflection. */
public final class PlayLineNativeDriver {
  private final ValueAnimatedNode value = new ValueAnimatedNode();
  private FrameBasedAnimationDriver animation;
  private int animationId;

  public PlayLineNativeDriver(double initialValue) { value.mValue = initialValue; }

  public void start(int id, ReadableMap config) {
    if (animation != null) throw new IllegalStateException("Stop the previous animation first");
    animationId = id;
    animation = new FrameBasedAnimationDriver(config);
    animation.mId = id;
    animation.mAnimatedValue = value;
  }

  public void frame(long nanos) {
    if (animation != null) animation.runAnimationStep(nanos);
  }

  public int animationId() { return animationId; }
  public boolean active() { return animation != null; }
  public boolean finished() { return animation != null && animation.mHasFinished; }
  public double value() { return value.getValue(); }
  public void stop() { animation = null; }
}
