import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'native_scroll_lifecycle.dart';
import 'native_scroll_bridge.dart';

/// A default list controller keeps the same native command and presentation
/// boundary as explicitly controlled clipping lists.
class NativeScrollController extends ScrollController {
  NativeScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    super.debugLabel,
    super.onAttach,
    super.onDetach,
  });

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => NativeScrollGesturePosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
    debugLabel: debugLabel,
  );

  @override
  void attach(ScrollPosition position) {
    if (position is NativeScrollGesturePosition) {
      position._attachNativeOwner();
    }
    super.attach(position);
  }

  /// Request Android's own vertical ScrollView animation, without changing
  /// the duration/curve contract of Flutter animateTo.
  void nativeSmoothScrollTo(double value) {
    if (!hasClients) return;
    for (final position in List<ScrollPosition>.of(positions)) {
      if (axisDirectionToAxis(position.axisDirection) != Axis.vertical) {
        throw StateError(
          'Native smooth scrolling requires a vertical viewport',
        );
      }
      final binding = NativeScrollBridge.current.bindingForPosition(position);
      if (binding == null) {
        position.animateTo(
          value,
          duration: const Duration(milliseconds: 250),
          curve: Curves.decelerate,
        );
        continue;
      }
      binding.enqueueNativeSmoothScroll(value);
    }
  }

  @override
  void jumpTo(double value) {
    if (!hasClients) {
      super.jumpTo(value);
      return;
    }
    for (final position in List<ScrollPosition>.of(positions)) {
      final binding = NativeScrollBridge.current.bindingForPosition(position);
      if (binding == null) {
        position.jumpTo(value);
      } else {
        final horizontal =
            axisDirectionToAxis(position.axisDirection) == Axis.horizontal;
        binding.enqueueCommand('scrollTo', [
          horizontal ? value : 0.0,
          horizontal ? 0.0 : value,
          false,
        ]);
      }
    }
  }
}

enum NativeScrollGesturePhase { down, begin, up, cancel }

/// The owning ScrollPosition emits release before Flutter starts its ballistic
/// activity. ScrollEndNotification is later than release during a fling.
class NativeScrollGestureNotification extends Notification {
  const NativeScrollGestureNotification(
    this.position,
    this.phase, {
    this.velocity = Offset.zero,
  });
  final ScrollPosition position;
  final NativeScrollGesturePhase phase;
  final Offset velocity;
}

class _NativeScrollPointerState {
  bool cancelled = false;
}

class NativeScrollGesturePosition extends ScrollPositionWithSingleContext {
  NativeScrollGesturePosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  _NativeScrollPointerState _pointerState = _NativeScrollPointerState();
  NativeScrollBridge? _nativeOwnerBridge;
  ScrollableState? _nativeOwner;

  void _attachNativeOwner() {
    final owner = context;
    if (owner is! ScrollableState) return;
    final bridge = NativeScrollBridge.current;
    if (!identical(_nativeOwnerBridge, bridge) ||
        !identical(_nativeOwner, owner)) {
      _releaseNativeOwner();
    }
    final binding = bridge.acquireScrollBinding(
      owner: owner,
      mountLease: this,
      position: this,
      viewId: View.of(owner.context).viewId,
    );
    if (binding == null) return;
    _nativeOwnerBridge = bridge;
    _nativeOwner = owner;
  }

  void _releaseNativeOwner() {
    if (_nativeOwner case final owner?) {
      _nativeOwnerBridge?.releaseScrollBinding(owner: owner, mountLease: this);
    }
    _nativeOwnerBridge = null;
    _nativeOwner = null;
  }

  @override
  void dispose() {
    _releaseNativeOwner();
    super.dispose();
  }

  /// Native presentation must not invent drag, momentum, or jump events, and
  /// must not cancel a Flutter activity merely because its acknowledgement
  /// arrived. The binding suppresses event echo around this call.
  void acceptNativeSmoothScroll() => goIdle();

  void applyNativeOffset(double value) {
    if (hasPixels && pixels != value) forcePixels(value);
  }

  @override
  void absorb(ScrollPosition other) {
    super.absorb(other);
    if (other is NativeScrollGesturePosition)
      _pointerState = other._pointerState;
  }

  void recordPointerCancel() => _pointerState.cancelled = true;

  void _notify(
    NativeScrollGesturePhase phase, [
    Offset velocity = Offset.zero,
  ]) {
    if (phase == NativeScrollGesturePhase.down) _pointerState.cancelled = false;
    NativeScrollGestureNotification(
      this,
      phase,
      velocity: velocity,
    ).dispatch(context.notificationContext);
  }

  @override
  ScrollHoldController hold(VoidCallback holdCancelCallback) {
    _notify(NativeScrollGesturePhase.down);
    return super.hold(holdCancelCallback);
  }

  @override
  Drag drag(DragStartDetails details, VoidCallback dragCancelCallback) {
    _notify(NativeScrollGesturePhase.begin);
    return _NativeScrollDrag(
      super.drag(details, dragCancelCallback) as ScrollDragController,
    );
  }
}

class _NativeScrollDrag implements Drag {
  _NativeScrollDrag(this.delegate);
  final ScrollDragController delegate;
  void notify(NativeScrollGesturePhase phase, [Offset velocity = Offset.zero]) {
    final owner = delegate.delegate;
    if (owner is NativeScrollGesturePosition) owner._notify(phase, velocity);
  }

  @override
  void update(DragUpdateDetails details) => delegate.update(details);
  @override
  void end(DragEndDetails details) {
    final owner = delegate.delegate;
    if (owner is NativeScrollGesturePosition && owner._pointerState.cancelled) {
      notify(NativeScrollGesturePhase.cancel);
      delegate.cancel();
    } else {
      notify(NativeScrollGesturePhase.up, details.velocity.pixelsPerSecond);
      delegate.end(details);
    }
  }

  @override
  void cancel() {
    notify(NativeScrollGesturePhase.cancel);
    delegate.cancel();
  }
}

/// ViewCompat.postOnAnimationDelayed: reaching the delay only makes the
/// callback eligible; a real animation frame must execute it. Cancel both
/// phases when a new touch or owner disposal invalidates the callback.
CancelScrollFrame scheduleNativeScrollFrame(
  void Function() callback,
  Duration delay,
) {
  int? frame;
  var cancelled = false;
  final timer = Timer(delay, () {
    frame = SchedulerBinding.instance.scheduleFrameCallback((_) {
      frame = null;
      if (!cancelled) callback();
    });
  });
  return () {
    cancelled = true;
    timer.cancel();
    if (frame != null)
      SchedulerBinding.instance.cancelFrameCallbackWithId(frame!);
  };
}
