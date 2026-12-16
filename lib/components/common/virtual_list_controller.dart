import 'dart:async';
import 'dart:math' as math;

import '../../utils/interaction_manager.dart';
import '../../utils/native_modules/timing.dart' show nativeTimeoutMilliseconds;
import 'virtual_list_window.dart';

/// Window state advances at event/task delivery, independently of the next
/// Flutter layout. Rendering consumes that state without inventing scrolls.
class VirtualListWindowController {
  VirtualListWindowController({required this.onChanged});
  final void Function() onChanged;
  CellRange? _cells;
  CellRange get cells => _cells ?? (first: 0, last: -1);
  int count = 0, initialCount = 12, batch = 4, window = 8;
  double extent = 0, endThreshold = 2;
  double offset = 0, visible = 0, contentLength = 0, velocity = 0;
  int timestamp = 0;
  bool active = true, _highPriorityInProgress = false;
  Timer? _timer;
  InteractionTaskHandle? _interactionTask;
  Object? _pending;

  void configure({
    required int count,
    required int initialCount,
    required int batch,
    required int window,
    required double extent,
    required double endThreshold,
    required double visible,
    required double contentLength,
    required bool propsChanged,
  }) {
    final changed =
        this.count != count ||
        this.visible != visible ||
        this.contentLength != contentLength ||
        propsChanged;
    if (_cells == null) {
      _cells = (first: 0, last: math.min(count, initialCount) - 1);
    } else if (this.count != count) {
      _cells = constrainVirtualListWindow(cells, count, batch);
    }
    this.count = count;
    this.initialCount = initialCount;
    this.batch = batch;
    this.window = window;
    this.extent = extent;
    this.endThreshold = endThreshold;
    this.visible = visible;
    this.contentLength = contentLength;
    if (changed) _didUpdate();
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
      final distance = offset - cells.first * extent;
      if (distance < 0 || (velocity < -2 && distance < visible)) return true;
    }
    if (cells.last >= 0 && cells.last < count - 1) {
      final distance = cells.last * extent - (offset + visible);
      if (distance < 0 ||
          (velocity > 2 && distance < endThreshold * visible / 2)) {
        return true;
      }
    }
    return false;
  }

  void _didUpdate() {
    final wasHighPriority = _highPriorityInProgress;
    _schedule();
    if (wasHighPriority) _highPriorityInProgress = false;
  }

  void _schedule() {
    if (!active) return;
    if (_highPriority() && !_highPriorityInProgress) {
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
    if (_cells == null || visible <= 0 || contentLength <= 0) return;
    final next = computeVirtualListWindow(
      count: count,
      extent: extent,
      batch: batch,
      window: window,
      previous: cells,
      offset: offset,
      visibleLength: visible,
      velocity: velocity,
    );
    if (next == cells) return;
    _cells = next;
    onChanged();
    _didUpdate();
  }

  void _abort() {
    _timer?.cancel();
    _timer = null;
    _interactionTask?.cancel();
    _interactionTask = null;
    _pending = null;
  }

  void detach() {
    active = false;
    _abort();
  }

  void attach() {
    active = true;
    _schedule();
  }

  void dispose() => detach();
}
