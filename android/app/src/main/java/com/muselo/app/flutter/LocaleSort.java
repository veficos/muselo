package com.muselo.app.flutter;

import com.facebook.hermes.intl.Collator;
import java.util.Arrays;
import java.util.HashMap;
import java.util.ArrayList;
import java.util.List;

/** Synchronous collation for the original synchronous list sort consumer. */
public final class LocaleSort {
  private LocaleSort() {}
  public static int[] order(String[] values, String language, boolean descending) throws Exception {
    Collator collator = new Collator(Arrays.asList(language.replace('_', '-')), new HashMap<>());
    List<Integer> indexes = new ArrayList<>();
    for (int i = 0; i < values.length; i++) indexes.add(i);
    indexes.sort((a, b) -> {
      String left = values[a], right = values[b];
      int compared = left == null ? (right == null ? 0 : -1) : right == null ? 1 : (int) collator.compare(left, right);
      return descending ? -compared : compared;
    });
    int[] result = new int[indexes.size()];
    for (int i = 0; i < result.length; i++) result[i] = indexes.get(i);
    return result;
  }
}
