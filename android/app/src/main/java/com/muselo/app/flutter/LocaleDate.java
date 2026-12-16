package com.muselo.app.flutter;

import com.facebook.hermes.intl.DateTimeFormat;
import com.facebook.hermes.intl.JSRangeErrorException;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;

/** Default Date.toLocaleString path from the original RN 0.73.11 Hermes build. */
public final class LocaleDate {
  private LocaleDate() {}

  public static String format(long milliseconds) throws JSRangeErrorException {
    Map<String, Object> options = new HashMap<>();
    for (String field : new String[]{"year", "month", "day", "hour", "minute", "second"}) {
      options.put(field, "numeric");
    }
    return new DateTimeFormat(Collections.emptyList(), options).format(milliseconds);
  }
}
