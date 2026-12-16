/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.react.animated;

/**
 * Basic type of animated node that maps directly from {@code Animated.Value(x)} of Animated.js
 * library.
 */
/*package*/ class ValueAnimatedNode extends AnimatedNode {
  /*package*/ double mValue = Double.NaN;
  /*package*/ double mOffset = 0;

  public double getValue() {
    if (Double.isNaN(mOffset + mValue)) {
      this.update();
    }
    return mOffset + mValue;
  }
}
