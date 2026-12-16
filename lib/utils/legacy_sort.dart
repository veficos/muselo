// Adapted from Hermes lib/VM/JSLib/Sorting.cpp (RN 0.73.11).
// Copyright (c) Meta Platforms, Inc. and affiliates. MIT licensed.
// Full license: android/app/src/main/assets/hermes-sort-LICENSE.txt (shipped in
// the Android APK).

/// Original Hermes ordering for dense lists, including inconsistent comparisons
/// such as a duration subtraction producing NaN. A generic stable merge sort
/// does not preserve that ordering. No sparse-array or accessor emulation.
void legacyHermesSort<T>(List<T> values, num Function(T, T) compare) {
  if (values.length < 2) return;
  _HermesSort(values, compare).run();
}

class _HermesSort<T> {
  final List<T> values;
  final num Function(T, T) compare;
  final List<int> original;
  _HermesSort(this.values, this.compare)
    : original = List.generate(values.length, (i) => i);

  bool less(int a, int b) {
    final result = compare(values[a], values[b]);
    return result < 0
        ? true
        : result > 0
        ? false
        : original[a] < original[b];
  }

  void swap(int a, int b) {
    final value = values[a];
    values[a] = values[b];
    values[b] = value;
    final index = original[a];
    original[a] = original[b];
    original[b] = index;
  }

  void insertion(int begin, int end) {
    for (var i = begin + 1; i < end; i++) {
      for (var j = i; j > begin && less(j, j - 1); j--) {
        swap(j, j - 1);
      }
    }
  }

  void fixDown(int base, int begin, int end) {
    if (end - begin <= 1) return;
    final lastGood = base + (end - base - 2) ~/ 2;
    var i = begin;
    while (i <= lastGood) {
      var j = (i - base) * 2 + 1 + base;
      if (j + 1 < end && less(j, j + 1)) j++;
      if (!less(i, j)) break;
      swap(i, j);
      i = j;
    }
  }

  void heap(int begin, int end) {
    if (end - begin <= 1) return;
    for (var start = (end - begin - 2) ~/ 2 + begin; start >= begin; start--) {
      fixDown(begin, start, end);
    }
    while (end - begin > 1) {
      end--;
      swap(begin, end);
      fixDown(begin, begin, end);
    }
  }

  int partition(int left, int right) {
    final pivot = left + 1;
    var i = pivot + 1, j = right;
    while (true) {
      while (i <= j && less(i, pivot)) {
        i++;
      }
      while (i <= j && less(pivot, j)) {
        j--;
      }
      if (i >= j) break;
      swap(i, j);
      i++;
      j--;
    }
    if (j != pivot) swap(pivot, j);
    return j;
  }

  void quick(int limit, int left, int right) {
    while (true) {
      if (limit <= 0) {
        heap(left, right + 1);
        return;
      }
      swap(left + 1, left + ((right - left) >> 1));
      if (less(right, left + 1)) swap(right, left + 1);
      if (less(left + 1, left)) swap(left + 1, left);
      if (less(right, left + 1)) swap(right, left + 1);
      final j = partition(left, right);
      final leftSize = j - left, rightSize = right - j;
      if (leftSize <= rightSize) {
        if (leftSize > 6) {
          quick(limit - 1, left, j - 1);
        } else {
          insertion(left, j);
        }
        if (rightSize > 6) {
          left = j + 1;
          limit--;
          continue;
        }
        insertion(j + 1, right + 1);
      } else {
        if (rightSize > 6) {
          quick(limit - 1, j + 1, right);
        } else {
          insertion(j + 1, right + 1);
        }
        if (leftSize > 6) {
          right = j - 1;
          limit--;
          continue;
        }
        insertion(left, j);
      }
      return;
    }
  }

  void run() {
    if (values.length > 6) {
      quick((values.length.bitLength - 1) * 2, 0, values.length - 1);
    } else {
      insertion(0, values.length);
    }
  }
}
