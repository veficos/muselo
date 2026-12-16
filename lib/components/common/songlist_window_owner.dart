import 'dart:async';
import '../../utils/interaction_manager.dart';
import '../../utils/native_modules/timing.dart';
import '../../utils/native_modules/host_frame_dispatcher.dart';
import 'songlist_render_window.dart';

/// Vertical Songlist VirtualizedList state. Geometry is supplied only by layout
/// and scroll events; data changes constrain the existing window, not content.
class SonglistWindowOwner {
  SonglistWindowOwner({
    required this.keys,
    required this.requestCommit,
    required this.onEndReached,
  }) : window = songlistInitialWindow(keys.length);
  List<String> keys;
  SonglistWindow window;
  final metrics = SonglistMetrics();
  final void Function() requestCommit;
  final void Function() onEndReached;
  SonglistWindow? _pending;
  double visibleLength = 0, offset = 0, velocity = 0;
  double _sentEnd = 0;
  num? _timestamp;
  bool _highInProgress = false, _disposed = false;
  Timer? _batchTimer;
  InteractionTaskHandle? _interaction;

  void updateData(List<String> next) {
    if (keys.length != next.length) {
      window = songlistConstrainWindow(window, next.length);
      if (_pending != null) {
        _pending = songlistConstrainWindow(_pending!, next.length);
      }
    }
    keys = next;
  }

  bool commitPending() {
    final next = _pending;
    _pending = null;
    if (next == null || next == window) return false;
    window = next;
    return true;
  }

  void didCommit() {
    final wasHigh = _highInProgress;
    schedule();
    if (wasHigh) _highInProgress = false;
  }

  void onCell(int index, String key, double length, double cellOffset) {
    if (_disposed) return;
    if (metrics.notifyCell(index, key, length, cellOffset)) schedule();
  }

  void onContent(double length) {
    if (_disposed) return;
    metrics.notifyContent(length);
    schedule();
    _edge();
  }

  void onViewport(double length) {
    if (_disposed) return;
    visibleLength = length;
    schedule();
    _edge();
  }

  void onScroll(double pixels, double length, num timestamp) {
    if (_disposed) return;
    final dt = _timestamp == null
        ? 1
        : (timestamp - _timestamp!).clamp(1, double.infinity);
    velocity = (pixels - offset) / dt;
    offset = pixels;
    visibleLength = length;
    _timestamp = timestamp;
    _edge();
    schedule();
  }

  void _edge() {
    var distance = metrics.contentLength - visibleLength - offset;
    if (distance < 0.001) distance = 0;
    final within = distance <= 0.6 * visibleLength;
    if (window.last == keys.length - 1 &&
        within &&
        metrics.contentLength != _sentEnd) {
      _sentEnd = metrics.contentLength;
      onEndReached();
    }
    if (!within) _sentEnd = 0;
  }

  void schedule() {
    if (_disposed) return;
    final priority =
        metrics.average > 0 &&
        songlistShouldRenderWithPriority(
          keys: keys,
          metrics: metrics,
          window: window,
          offset: offset,
          visibleLength: visibleLength,
          velocity: velocity,
        );
    if (priority && !_highInProgress) {
      _highInProgress = true;
      _cancelBatch();
      _update();
    } else {
      if (_batchTimer != null || _interaction != null) return;
      void ready() {
        _batchTimer = null;
        _interaction = runAfterInteractions(() {
          _interaction = null;
          if (!_disposed) _update();
        });
      }

      _batchTimer = NativeTiming.isAvailable
          ? nativeTimeoutMilliseconds(50, ready)
          : HostFrameTimeout(50, ready);
    }
  }

  void _update() {
    final prior = _pending ?? window;
    final next = songlistAdjustWindow(
      keys: keys,
      metrics: metrics,
      previous: prior,
      offset: offset,
      visibleLength: visibleLength,
      velocity: velocity,
    );
    if (next == prior) return;
    _pending = next;
    requestCommit();
  }

  bool renders(int index) =>
      index < 10 || (index >= window.first && index <= window.last);

  void _cancelBatch() {
    _batchTimer?.cancel();
    _batchTimer = null;
    _interaction?.cancel();
    _interaction = null;
  }

  void dispose() {
    _disposed = true;
    _cancelBatch();
  }
}
