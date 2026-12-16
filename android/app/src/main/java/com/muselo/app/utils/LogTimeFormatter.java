package com.muselo.app.utils;

import java.util.Date;

/** Default Date.toLocaleString behavior used by the original RN 0.73.11 Hermes logger. */
public final class LogTimeFormatter {
  private LogTimeFormatter() {}

  public static String format(long milliseconds) {
    return Icu.format(milliseconds);
  }

  private static final class Icu {
    static String format(long milliseconds) {
      android.icu.util.ULocale locale = android.icu.util.ULocale.getDefault(
          android.icu.util.ULocale.Category.FORMAT);
      String pattern = ((android.icu.text.SimpleDateFormat)
          android.icu.text.DateFormat.getTimeInstance(android.icu.text.DateFormat.FULL, locale))
          .toPattern();
      StringBuilder fields = new StringBuilder();
      boolean literal = false;
      for (int i = 0; i < pattern.length(); i++) {
        char c = pattern.charAt(i);
        if (c == '\'') literal = !literal;
        else if (!literal) fields.append(c);
      }
      boolean twelveHour = fields.indexOf("h") >= 0 || fields.indexOf("K") >= 0;
      android.icu.text.DateFormat formatter = android.icu.text.DateFormat.getPatternInstance(
          twelveHour ? "yMdhms" : "yMdHms", locale);
      formatter.setTimeZone(android.icu.util.Calendar.getInstance(locale).getTimeZone());
      return formatter.format(new Date(milliseconds));
    }
  }
}
