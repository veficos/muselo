package com.muselo.app.flutter;

import android.icu.text.Collator;
import android.icu.util.ULocale;
import java.util.ArrayList;
import java.util.List;

/** 同步的 ICU 排序：返回排序后的下标，null 在最前，降序只反转比较结果（稳定）。 */
public final class LocaleSort {
  private LocaleSort() {}
  public static int[] order(String[] values, String language, boolean descending) {
    Collator collator = Collator.getInstance(ULocale.forLanguageTag(language.replace('_', '-')));
    collator.setDecomposition(Collator.CANONICAL_DECOMPOSITION);
    List<Integer> indexes = new ArrayList<>();
    for (int i = 0; i < values.length; i++) indexes.add(i);
    indexes.sort((a, b) -> {
      String left = values[a], right = values[b];
      int compared = left == null ? (right == null ? 0 : -1) : right == null ? 1 : collator.compare(left, right);
      return descending ? -compared : compared;
    });
    int[] result = new int[indexes.size()];
    for (int i = 0; i < result.length; i++) result[i] = indexes.get(i);
    return result;
  }
}
