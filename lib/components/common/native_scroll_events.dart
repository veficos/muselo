// Event semantics from React Native 0.73.11 OnScrollDispatchHelper,
// ReactScrollViewHelper and ScrollEvent (Meta Platforms, Inc., MIT).
// The full license is reproduced in virtual_list_window.dart.
import 'dart:math' as math;

import '../../utils/view_measurement.dart';

enum NativeScrollEventType {
  scroll('topScroll'),
  beginDrag('topScrollBeginDrag'),
  endDrag('topScrollEndDrag'),
  momentumBegin('topMomentumScrollBegin'),
  momentumEnd('topMomentumScrollEnd');

  const NativeScrollEventType(this.eventName);
  final String eventName;
}

/// Android's duplicate filter uses uptime, independently of the wall clock
/// used to throttle dispatch. Suppressed notifications still update this state.
class NativeScrollDispatchState {
  int _x = -2147483648, _y = -2147483648, _time = -11;
  double velocityX = 0, velocityY = 0;

  bool changed(int x, int y, int uptime) {
    final dt = uptime - _time;
    final dispatch = dt > 10 || x != _x || y != _y;
    if (dt != 0) {
      final f = measurementFloat32;
      velocityX = f(f((x - _x).toSigned(32).toDouble()) / f(dt.toDouble()));
      velocityY = f(f((y - _y).toSigned(32).toDouble()) / f(dt.toDouble()));
    }
    _x = x;
    _y = y;
    _time = uptime;
    return dispatch;
  }
}

/// The Paper payload deliberately has no timestamp/zoomScale field. Synthetic
/// events acquire their timestamp on JS delivery, not from native event uptime.
class NativeScrollEvent {
  const NativeScrollEvent(
    this.type,
    this.uptime,
    this.data, {
    this.pixels,
    this.viewId,
  });
  final NativeScrollEventType type;
  final int uptime;
  final Map<String, dynamic> data;
  final List<int>? pixels;
  final int? viewId;

  Map<String, dynamic> dataForDensity(double density) {
    final raw = pixels;
    if (raw == null) return data;
    double dip(int i) => measurementFloat32(
      measurementFloat32(raw[i].toDouble()) / measurementFloat32(density),
    );
    return {
      ...data,
      'contentOffset': {'x': dip(0), 'y': dip(1)},
      'contentSize': {'width': dip(2), 'height': dip(3)},
      'layoutMeasurement': {'width': dip(4), 'height': dip(5)},
    };
  }
}

/// Produces the native event boundary. Queueing/coalescing and gesture/physics
/// belong to its caller; this class does not synthesize those lifecycles.
class NativeScrollEvents {
  NativeScrollEvents({
    required this.uptime,
    required this.wallTime,
    required this.onEvent,
    this.onListener,
    this.nativeDispatch,
    this.throttle = 50,
    this.density = 1,
    this.target = 0,
  });
  final int Function() uptime, wallTime;
  final void Function(NativeScrollEvent) onEvent;
  final void Function(NativeScrollEventType, double, double)? onListener;

  /// An engine-owned producer replaces local filtering/emission as one unit.
  /// Native command execution can use this same instance's filtering state.
  final void Function(
    NativeScrollEvents,
    NativeScrollEventType?,
    double,
    double,
  )?
  nativeDispatch;
  final dispatchState = NativeScrollDispatchState();
  int throttle, target;
  int? viewId;
  double density;
  int x = 0, y = 0, width = 0, height = 0;
  int contentWidth = 0, contentHeight = 0;
  bool hasContent = true, hasDispatcher = true;
  int lastDispatch = 0;

  void notifyScroll() {
    if (nativeDispatch case final dispatch?) {
      dispatch(this, null, 0, 0);
      return;
    }
    if (dispatchState.changed(x, y, uptime())) {
      emit(
        NativeScrollEventType.scroll,
        velocityX: dispatchState.velocityX,
        velocityY: dispatchState.velocityY,
      );
    }
  }

  void emit(
    NativeScrollEventType type, {
    double velocityX = 0,
    double velocityY = 0,
  }) {
    if (nativeDispatch case final dispatch?) {
      dispatch(this, type, velocityX, velocityY);
      return;
    }
    final now = wallTime();
    if (throttle >= math.max(17, now - lastDispatch) || !hasContent) return;
    final f = measurementFloat32;
    final vx = f(velocityX), vy = f(velocityY);
    onListener?.call(type, vx, vy);
    if (!hasDispatcher) return;
    double dip(int value) => f(f(value.toDouble()) / f(density));
    onEvent(
      NativeScrollEvent(
        type,
        uptime(),
        {
          'contentInset': {
            'top': 0.0,
            'bottom': 0.0,
            'left': 0.0,
            'right': 0.0,
          },
          'contentOffset': {'x': dip(x), 'y': dip(y)},
          'contentSize': {
            'width': dip(contentWidth),
            'height': dip(contentHeight),
          },
          'layoutMeasurement': {'width': dip(width), 'height': dip(height)},
          'velocity': {'x': vx, 'y': vy},
          'target': target,
          'responderIgnoreScroll': true,
        },
        pixels: [x, y, contentWidth, contentHeight, width, height],
        viewId: viewId,
      ),
    );
    lastDispatch = now;
  }
}
