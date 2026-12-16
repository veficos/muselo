// Derived from React Native VirtualizeUtils/ListMetricsAggregator/VirtualizedList.
// Copyright (c) Meta Platforms, Inc. and affiliates. MIT licensed.
// Vertical, non-nested Songlist path.
import 'dart:math' as math;

class SonglistWindow {
  final int first, last;
  const SonglistWindow(this.first, this.last);
  @override
  bool operator ==(Object other) =>
      other is SonglistWindow && first == other.first && last == other.last;
  @override
  int get hashCode => Object.hash(first, last);
}

class SonglistCellMetrics {
  final int index;
  final double length, offset;
  SonglistCellMetrics(this.index, this.length, this.offset);
}

class SonglistMetrics {
  final _cells = <String, SonglistCellMetrics>{};
  double average = 0, _measuredLength = 0;
  int _measuredCount = 0;
  int highestMeasuredIndex = 0;
  double contentLength = 0;
  bool hasContentLength = false;

  bool notifyCell(int index, String key, double length, double offset) {
    final previous = _cells[key];
    if (previous == null ||
        previous.offset != offset ||
        previous.length != length) {
      if (previous == null) {
        _measuredLength += length;
        _measuredCount++;
      } else {
        _measuredLength += length - previous.length;
      }
      average = _measuredLength / _measuredCount;
      _cells[key] = SonglistCellMetrics(index, length, offset);
      highestMeasuredIndex = math.max(highestMeasuredIndex, index);
      return true;
    }
    return false;
  }

  void notifyContent(double length) {
    contentLength = length;
    hasContentLength = true;
  }

  SonglistCellMetrics approximate(int index, List<String> keys) {
    if (index < 0 || index >= keys.length) {
      throw RangeError.index(index, keys);
    }
    final measured = _cells[keys[index]];
    if (measured != null && measured.index == index) return measured;
    return SonglistCellMetrics(index, average, average * index);
  }
}

SonglistWindow songlistInitialWindow(
  int count, {
  int initialNumToRender = 10,
}) => SonglistWindow(0, math.min(count, initialNumToRender) - 1);

SonglistWindow songlistConstrainWindow(
  SonglistWindow cells,
  int count, {
  int maxToRenderPerBatch = 4,
}) {
  final lastPossible = count - 1;
  final maxFirst = math.max(0, lastPossible - maxToRenderPerBatch);
  return SonglistWindow(
    cells.first.clamp(0, maxFirst),
    math.min(lastPossible, cells.last),
  );
}

List<int?> songlistOverlappingOffsets(
  List<double> offsets,
  List<String> keys,
  SonglistMetrics metrics,
  double zoomScale,
) {
  final result = List<int?>.filled(offsets.length, null);
  for (var oi = 0; oi < offsets.length; oi++) {
    final currentOffset = offsets[oi];
    var left = 0, right = keys.length - 1;
    while (left <= right) {
      final mid = left + ((right - left) / 2).floor();
      final frame = metrics.approximate(mid, keys);
      final start = frame.offset * zoomScale;
      final end = (frame.offset + frame.length) * zoomScale;
      if ((mid == 0 && currentOffset < start) ||
          (mid != 0 && currentOffset <= start)) {
        right = mid - 1;
      } else if (currentOffset > end) {
        left = mid + 1;
      } else {
        result[oi] = mid;
        break;
      }
    }
  }
  return result;
}

int songlistNewRangeCount(SonglistWindow previous, SonglistWindow next) {
  final overlap = math
      .max(
        0,
        1 +
            math.min(next.last, previous.last) -
            math.max(next.first, previous.first),
      )
      .toInt();
  return next.last - next.first + 1 - overlap;
}

SonglistWindow songlistComputeWindow({
  required List<String> keys,
  required SonglistMetrics metrics,
  required SonglistWindow previous,
  required double offset,
  required double visibleLength,
  required double velocity,
  double zoomScale = 1,
  int maxToRenderPerBatch = 4,
  int windowSize = 8,
}) {
  final count = keys.length;
  if (count == 0) return const SonglistWindow(0, -1);
  final visibleBegin = math.max(0.0, offset);
  final visibleEnd = visibleBegin + visibleLength;
  final overscanLength = (windowSize - 1) * visibleLength;
  const leadFactor = 0.5;
  final preference = velocity > 1
      ? 'after'
      : velocity < -1
      ? 'before'
      : 'none';
  final overscanBegin = math.max(
    0.0,
    visibleBegin - (1 - leadFactor) * overscanLength,
  );
  final overscanEnd = math.max(0.0, visibleEnd + leadFactor * overscanLength);
  final lastOffset = metrics.approximate(count - 1, keys).offset * zoomScale;
  if (lastOffset < overscanBegin) {
    return SonglistWindow(
      math.max(0, count - 1 - maxToRenderPerBatch),
      count - 1,
    );
  }
  final overlap = songlistOverlappingOffsets(
    [overscanBegin, visibleBegin, visibleEnd, overscanEnd],
    keys,
    metrics,
    zoomScale,
  );
  final overscanFirst = overlap[0] ?? 0;
  var first = overlap[1] ?? math.max(0, overscanFirst);
  final overscanLast = overlap[3] ?? count - 1;
  var last =
      overlap[2] ?? math.min(overscanLast, first + maxToRenderPerBatch - 1);
  final visible = SonglistWindow(first, last);
  var newCount = songlistNewRangeCount(previous, visible);
  while (true) {
    if (first <= overscanFirst && last >= overscanLast) break;
    final maxNew = newCount >= maxToRenderPerBatch;
    final firstAdds = first <= previous.first || first > previous.last;
    final incrementFirst = first > overscanFirst && (!maxNew || !firstAdds);
    final lastAdds = last >= previous.last || last < previous.first;
    final incrementLast = last < overscanLast && (!maxNew || !lastAdds);
    if (maxNew && !incrementFirst && !incrementLast) break;
    if (incrementFirst &&
        !(preference == 'after' && incrementLast && lastAdds)) {
      if (firstAdds) newCount++;
      first--;
    }
    if (incrementLast &&
        !(preference == 'before' && incrementFirst && firstAdds)) {
      if (lastAdds) newCount++;
      last++;
    }
  }
  if (!(last >= first &&
      first >= 0 &&
      last < count &&
      first >= overscanFirst &&
      last <= overscanLast &&
      first <= visible.first &&
      last >= visible.last)) {
    throw StateError('Bad window calculation: $first,$last for $count');
  }
  return SonglistWindow(first, last);
}

SonglistWindow songlistAdjustWindow({
  required List<String> keys,
  required SonglistMetrics metrics,
  required SonglistWindow previous,
  required double offset,
  required double visibleLength,
  required double velocity,
  double zoomScale = 1,
  int pendingScrollUpdateCount = 0,
}) {
  if (visibleLength <= 0 ||
      metrics.contentLength <= 0 ||
      pendingScrollUpdateCount > 0) {
    return previous.last >= keys.length
        ? songlistConstrainWindow(previous, keys.length)
        : previous;
  }
  return songlistComputeWindow(
    keys: keys,
    metrics: metrics,
    previous: previous,
    offset: offset,
    visibleLength: visibleLength,
    velocity: velocity,
    zoomScale: zoomScale,
  );
}

bool songlistShouldRenderWithPriority({
  required List<String> keys,
  required SonglistMetrics metrics,
  required SonglistWindow window,
  required double offset,
  required double visibleLength,
  required double velocity,
  double onStartReachedThreshold = 2,
  double onEndReachedThreshold = 0.6,
}) {
  var high = false;
  if (window.first > 0) {
    final top = offset - metrics.approximate(window.first, keys).offset;
    high =
        top < 0 ||
        (velocity < -2 && top < onStartReachedThreshold * visibleLength / 2);
  }
  if (!high && window.last >= 0 && window.last < keys.length - 1) {
    final bottom =
        metrics.approximate(window.last, keys).offset -
        (offset + visibleLength);
    high =
        bottom < 0 ||
        (velocity > 2 && bottom < onEndReachedThreshold * visibleLength / 2);
  }
  return high;
}
