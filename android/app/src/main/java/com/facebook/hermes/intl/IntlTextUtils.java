/*
 * Copyright (c) Meta Platforms, Inc. and affiliates.
 *
 * This source code is licensed under the MIT license found in the
 * LICENSE file in the root directory of this source tree.
 */

package com.facebook.hermes.intl;

public class IntlTextUtils {

  public static boolean isASCIILetter(char c) {
    return ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'));
  }

  public static boolean isASCIIDigit(char c) {
    return (c >= '0' && c <= '9');
  }

  public static boolean isASCIILetterOrDigit(char c) {
    return isASCIILetter(c) || isASCIIDigit(c);
  }

  public static boolean isAlphaNum(CharSequence name, int start, int end, int min, int max) {
    assert (start >= 0 && end >= 0 && start <= name.length() && end <= name.length());

    if (end >= name.length()) return false;

    int length = end - start + 1;
    if (length < min || length > max) {
      return false;
    }

    for (int idx = start; idx <= end; idx++) {
      char c = name.charAt(idx);
      if (!isASCIILetterOrDigit(c)) {
        return false;
      }
    }

    return true;
  }

  public static boolean isUnicodeExtensionKeyTypeItem(CharSequence token, int start, int end) {
    // https://unicode.org/reports/tr35/#Unicode_Language_and_Locale_Identifiers
    // = alphanum alpha ;
    return isAlphaNum(token, start, end, 3, 8);
  }
}
