/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.react.bridge;

import com.facebook.common.logging.FLog;
import com.facebook.proguard.annotations.DoNotStrip;

/** No soft-exception listeners are installed in this port, so every soft exception is logged. */
@DoNotStrip
public class ReactSoftExceptionLogger {
  @DoNotStrip
  public static void logSoftException(final String category, final Throwable cause) {
    FLog.e(category, "Unhandled SoftException", cause);
  }
}
