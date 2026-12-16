// ReactScrollView 0.73.11 touch/post-touch state machine (Meta, MIT).
// Full license notice: virtual_list_window.dart.
import '../../utils/view_measurement.dart';
import 'native_scroll_events.dart';

typedef CancelScrollFrame = void Function();
typedef ScheduleScrollFrame =
    CancelScrollFrame Function(void Function(), Duration);

/// A scheduled callback runs on an animation frame after its delay. Elapsed
/// wall time without a frame must never count as multiple stable checks.
class NativeScrollLifecycle {
  NativeScrollLifecycle({
    required this.events,
    required this.scheduleFrame,
    this.onGesture,
    this.prepareEvent,
  });
  final NativeScrollEvents events;
  final ScheduleScrollFrame scheduleFrame;
  final void Function(String)? onGesture;
  final void Function()? prepareEvent;
  bool enabled = true, sendMomentum = true;
  bool dragging = false, activelyScrolling = false;
  int? stableFrames;
  CancelScrollFrame? _cancelFrame;
  Object? _pending;
  bool get pending => _pending != null;

  void _emit(
    NativeScrollEventType type, {
    double velocityX = 0,
    double velocityY = 0,
  }) {
    prepareEvent?.call();
    events.emit(type, velocityX: velocityX, velocityY: velocityY);
  }

  void down() {
    if (!enabled) return;
    _cancel();
  }

  void beginDrag() {
    if (!enabled) return;
    onGesture?.call('start');
    _emit(NativeScrollEventType.beginDrag);
    dragging = true;
  }

  void up(double velocityX, double velocityY) {
    if (!enabled || !dragging) return;
    _emit(
      NativeScrollEventType.endDrag,
      velocityX: velocityX,
      velocityY: velocityY,
    );
    onGesture?.call('end');
    dragging = false;
    fling(measurementRoundPixel(velocityX), measurementRoundPixel(velocityY));
  }

  void cancelDrag() {}

  void scrollChanged() {
    activelyScrolling = true;
    events.notifyScroll();
  }

  void fling(int velocityX, int velocityY) {
    if (pending) return;
    if (sendMomentum) {
      _emit(
        NativeScrollEventType.momentumBegin,
        velocityX: velocityX.toDouble(),
        velocityY: velocityY.toDouble(),
      );
    }
    activelyScrolling = false;
    stableFrames = 0;
    final token = _pending = Object();
    void check() {
      _cancelFrame = null;
      if (!identical(token, _pending)) return;
      if (activelyScrolling) {
        activelyScrolling = false;
        stableFrames = 0;
      } else {
        stableFrames = stableFrames! + 1;
        if (stableFrames! >= 3) {
          _pending = null;
          stableFrames = null;
          if (sendMomentum) _emit(NativeScrollEventType.momentumEnd);
          return;
        }
      }
      _cancelFrame = scheduleFrame(check, const Duration(milliseconds: 20));
    }

    _cancelFrame = scheduleFrame(check, const Duration(milliseconds: 20));
  }

  void _cancel() {
    _cancelFrame?.call();
    _cancelFrame = null;
    _pending = null;
    stableFrames = null;
  }

  /// An unmounted consumer cannot receive later native events. Release its
  /// Flutter scheduler ownership without inventing an end-drag event.
  void dispose() => _cancel();
}
