// Window calculation follows the actual FlatList dependency,
// react-native/node_modules/@react-native/virtualized-lists 0.73.4:
// Lists/VirtualizeUtils.js, VirtualizedList.js and ListMetricsAggregator.js
// (Meta Platforms, Inc., MIT license).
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
import 'dart:async';
import 'dart:math' as math;
import '../../../components/common/virtual_list_window.dart';
import '../../../utils/interaction_manager.dart';
import '../../../utils/native_modules/timing.dart'
    show nativeTimeoutMilliseconds;

/// Variable-size lyric frames use the original VirtualizedList approximation:
/// measured frames retain their native offset; unknown frames use mean length.
typedef LyricFrame = ({double offset, double length});

CellRange computeLyricWindow({
  required int count,
  required LyricFrame Function(int index) frame,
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
  if (frame(count - 1).offset * zoomScale < overscanBegin) {
    return (first: math.max(0, count - 1 - batch), last: count - 1);
  }

  int? overlap(double position) {
    var left = 0, right = count - 1;
    while (left <= right) {
      final mid = left + ((right - left) >> 1);
      final cell = frame(mid);
      final start = cell.offset * zoomScale;
      final end = (cell.offset + cell.length) * zoomScale;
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

/// The lyric list has no sticky headers, nested lists or getItemLayout.
/// Defaults match its original FlatList: batch 10, window 21, delay 50ms.
class LyricWindowController {
  LyricWindowController({required this.onChanged});
  final void Function() onChanged;
  final _frames = <int, LyricFrame>{};
  CellRange? _cells;
  CellRange get cells => _cells ?? (first: 0, last: -1);
  int count = 0, initialCount = 10, highestMeasured = 0;
  double averageLength = 0, _totalLength = 0;
  double offset = 0, visible = 0, contentLength = 0, velocity = 0;
  int timestamp = 0;
  bool active = true, _highPriorityInProgress = false;
  Timer? _timer;
  InteractionTaskHandle? _interactionTask;
  Object? _pending;
  int _queuedUpdates = 0;

  List<CellRange> get regions => virtualListRegions(
    count: count,
    initialCount: initialCount,
    window: cells,
  );
  LyricFrame frame(int index) =>
      _frames[index] ?? (offset: averageLength * index, length: averageLength);

  void recordFrame(int index, LyricFrame next) {
    final old = _frames[index];
    if (old == next) return;
    _totalLength += next.length - (old?.length ?? 0);
    _frames[index] = next;
    averageLength = _totalLength / _frames.length;
    highestMeasured = math.max(highestMeasured, index);
    _schedule();
  }

  double spacer(int first, int last, {required bool isLast}) {
    if (isLast) last = highestMeasured.clamp(first - 1, last);
    final begin = frame(first), end = frame(last);
    return math.max(0, end.offset + end.length - begin.offset);
  }

  void reset() {
    _abort();
    _frames.clear();
    _totalLength = 0;
    averageLength = 0;
    highestMeasured = 0;
    _cells = null;
    _queuedUpdates = 0;
    offset = 0;
    contentLength = 0;
    timestamp = 0;
    velocity = 0;
  }

  void configure({
    required int count,
    required int initialCount,
    required double visible,
    required double contentLength,
  }) {
    final changed =
        this.count != count ||
        this.initialCount != initialCount ||
        this.visible != visible ||
        this.contentLength != contentLength;
    if (_cells == null) {
      _cells = (first: 0, last: math.min(count, initialCount) - 1);
    } else if (this.count != count) {
      _cells = constrainVirtualListWindow(cells, count, 10);
    }
    this.count = count;
    this.initialCount = initialCount;
    this.visible = visible;
    this.contentLength = contentLength;
    if (changed) _schedule();
  }

  void onScroll({
    required double offset,
    required double visible,
    required double contentLength,
    required int timestamp,
  }) {
    final dt = this.timestamp != 0
        ? math.max(1, timestamp - this.timestamp)
        : 1;
    velocity = (offset - this.offset) / dt;
    this.offset = offset;
    this.visible = visible;
    this.contentLength = contentLength;
    this.timestamp = timestamp;
    _schedule();
  }

  void endDrag(double velocity) => this.velocity = velocity;
  void momentumEnd() => velocity = 0;
  bool _highPriority() {
    if (cells.first > 0) {
      final distance = offset - frame(cells.first).offset;
      if (distance < 0 || (velocity < -2 && distance < visible)) return true;
    }
    if (cells.last >= 0 && cells.last < count - 1) {
      final distance = frame(cells.last).offset - (offset + visible);
      if (distance < 0 || (velocity > 2 && distance < visible)) return true;
    }
    return false;
  }

  void didCommit() {
    final wasHigh = _highPriorityInProgress;
    _schedule();
    if (wasHigh) _highPriorityInProgress = false;
  }

  void _schedule() {
    if (!active) return;
    if (averageLength > 0 && _highPriority() && !_highPriorityInProgress) {
      _highPriorityInProgress = true;
      _abort();
      _update();
    } else if (_pending == null) {
      final token = _pending = Object();
      _timer = nativeTimeoutMilliseconds(50, () {
        _timer = null;
        _interactionTask = runAfterInteractions(() {
          _interactionTask = null;
          if (!active || !identical(token, _pending)) return;
          _pending = null;
          _update();
        });
      });
    }
  }

  void _update() {
    if (_cells == null) return;
    _queuedUpdates++;
    onChanged();
  }

  bool flushUpdates() {
    var changed = false;
    final queued = _queuedUpdates;
    _queuedUpdates = 0;
    for (var i = 0; i < queued; i++) {
      if (_cells == null || visible <= 0 || contentLength <= 0) continue;
      final next = computeLyricWindow(
        count: count,
        frame: frame,
        batch: 10,
        window: 21,
        previous: cells,
        offset: offset,
        visibleLength: visible,
        velocity: velocity,
      );
      if (next == cells) continue;
      _cells = next;
      changed = true;
    }
    return changed;
  }

  void _abort() {
    _timer?.cancel();
    _timer = null;
    _interactionTask?.cancel();
    _interactionTask = null;
    _pending = null;
  }

  void dispose() {
    active = false;
    _abort();
  }
}
