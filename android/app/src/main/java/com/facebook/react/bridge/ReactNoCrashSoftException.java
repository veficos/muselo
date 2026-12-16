/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.react.bridge;

/** Marks a soft exception that must only be logged, never crash. */
public class ReactNoCrashSoftException extends RuntimeException {
  public ReactNoCrashSoftException(Throwable e) {
    super(e);
  }
}
