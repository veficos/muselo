/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.react.bridge;

/**
 * Utility class to make assertions that should not hard-crash the app but instead be handled by the
 * Catalyst app {@link JSExceptionHandler}. See the javadoc on that class for more information about
 * our opinion on when these assertions should be used as opposed to assertions that might throw
 * AssertionError Throwables that will cause the app to hard crash.
 */
public class SoftAssertions {

  /**
   * Asserts the given condition; if it doesn't hold, logs an {@link AssertionException} with
   * ReactSoftExceptionLogger instead of throwing.
   */
  public static void assertCondition(boolean condition, String message) {
    if (!condition) {
      ReactSoftExceptionLogger.logSoftException("SoftAssertions", new AssertionException(message));
    }
  }
}
