// Window calculation ported from @react-native/virtualized-lists 0.72.8,
// Lists/VirtualizeUtils.js (Meta Platforms, Inc., MIT license).
/*
MIT License

Copyright (c) Meta Platforms, Inc. and affiliates.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/
import 'dart:math' as math;

typedef CellRange = ({int first, int last});

/// Inclusive ranges: (first: 0, last: -1) represents an empty window.
/// Indices are FlatList rows, not the songs inside a multi-column row.
CellRange computeVirtualListWindow({
  required int count,
  required double extent,
  required int batch,
  required int window,
  required CellRange previous,
  required double offset,
  required double visibleLength,
  required double velocity,
  double zoomScale = 1,
}) {
  if (count == 0) return (first: 0, last: -1);
  final begin = math.max(0.0, offset);
  final end = begin + visibleLength;
  final overscan = (window - 1) * visibleLength;
  final overscanBegin = math.max(0.0, begin - overscan * .5);
  final overscanEnd = math.max(0.0, end + overscan * .5);
  if ((count - 1) * extent * zoomScale < overscanBegin) {
    return (first: math.max(0, count - 1 - batch), last: count - 1);
  }

  int? overlap(double position) {
    var left = 0, right = count - 1;
    while (left <= right) {
      final mid = left + ((right - left) >> 1);
      final start = mid * extent * zoomScale;
      final end = (mid * extent + extent) * zoomScale;
      if (mid == 0 ? position < start : position <= start) {
        right = mid - 1;
      } else if (position > end) {
        left = mid + 1;
      } else {
        return mid;
      }
    }
    return null;
  }

  final overscanFirst = overlap(overscanBegin) ?? 0;
  var first = overlap(begin) ?? math.max(0, overscanFirst);
  final overscanLast = overlap(overscanEnd) ?? count - 1;
  var last = overlap(end) ?? math.min(overscanLast, first + batch - 1);
  var newCells =
      last -
      first +
      1 -
      math.max(
        0,
        1 + math.min(last, previous.last) - math.max(first, previous.first),
      );
  while (true) {
    if (first <= overscanFirst && last >= overscanLast) break;
    final maxNew = newCells >= batch;
    final firstAdds = first <= previous.first || first > previous.last;
    final growFirst = first > overscanFirst && (!maxNew || !firstAdds);
    final lastAdds = last >= previous.last || last < previous.first;
    final growLast = last < overscanLast && (!maxNew || !lastAdds);
    if (maxNew && !growFirst && !growLast) break;
    if (growFirst && !(velocity > 1 && growLast && lastAdds)) {
      if (firstAdds) newCells++;
      first--;
    }
    if (growLast && !(velocity < -1 && growFirst && firstAdds)) {
      if (lastAdds) newCells++;
      last++;
    }
  }
  return (first: first, last: last);
}

CellRange constrainVirtualListWindow(CellRange cells, int count, int batch) => (
  first: math.max(0, math.min(count - 1 - batch, cells.first)),
  last: math.min(count - 1, cells.last),
);

/// The initial region remains mounted when the viewport moves away. Other
/// regions are unioned without instantiating any of the intervening spacers.
List<CellRange> virtualListRegions({
  required int count,
  required int initialCount,
  required CellRange window,
  Iterable<CellRange> additional = const [],
}) {
  if (count == 0) return const [];
  final ranges =
      <CellRange>[
          (first: 0, last: math.min(count, initialCount) - 1),
          window,
          ...additional,
        ].where((r) => r.last >= r.first).toList()
        ..sort((a, b) => a.first.compareTo(b.first));
  final result = <CellRange>[];
  for (final r in ranges) {
    if (result.isEmpty || r.first > result.last.last + 1) {
      result.add(r);
    } else {
      result[result.length - 1] = (
        first: result.last.first,
        last: math.max(result.last.last, r.last),
      );
    }
  }
  return result;
}
