/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.hermes.intl;

public class LocaleObject {
  public static ILocaleObject createDefault() {
    return LocaleObjectICU.createDefault();
  }

  public static ILocaleObject createFromLocaleId(String localeId) throws JSRangeErrorException {
    return LocaleObjectICU.createFromLocaleId(localeId);
  }
}
