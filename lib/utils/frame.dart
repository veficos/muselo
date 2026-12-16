import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show GlobalKey;
import 'native_modules/timing.dart';
import 'native_modules/host_frame_dispatcher.dart';

final _portableFrames = <int, void Function()>{};
int _nextPortableFrame = -1;

/// Android's original native RAF timing. The explicit owner override lets a
/// host exercise the same registry and bridge on other platforms.
int requestAnimationFrame(
  void Function() callback, {
  bool afterHostCommit = false,
}) {
  if (NativeTiming.isAvailable) {
    return NativeTiming.current.requestAnimationFrame((_) => callback());
  }
  final id = _nextPortableFrame--;
  _portableFrames[id] = callback;
  if (afterHostCommit) {
    requestLayoutFrame(() => _portableFrames.remove(id)?.call());
  } else {
    hostNativeFrames.postTimer(() => _portableFrames.remove(id)?.call());
  }
  return id;
}

/// Flutter layout completion for adapters whose original entry was an onLayout
/// or native mount event. This is deliberately separate from a native RAF.
void requestLayoutFrame(void Function() callback) {
  final binding = SchedulerBinding.instance;
  binding.addPostFrameCallback((_) => callback());
  binding.scheduleFrame();
}

/// RN commits a legacy setState (e.g. setVisible(true)) before the
/// requestAnimationFrame callback that uses the new child's ref. Flutter only
/// schedules that build, and the native Choreographer RAF can fire first; the
/// call would then be dropped (first-open does nothing). When [key] is not yet
/// mounted and a Flutter frame is pending, run [callback] right after that
/// frame. In every other case this is exactly [requestAnimationFrame].
int requestAnimationFrameWhenMounted(
  GlobalKey key,
  void Function() callback, {
  bool afterHostCommit = false,
}) {
  return requestAnimationFrame(() {
    final binding = SchedulerBinding.instance;
    final phase = binding.schedulerPhase;
    final frameCanStillMount = binding.hasScheduledFrame ||
        phase == SchedulerPhase.transientCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks ||
        phase == SchedulerPhase.persistentCallbacks;
    if (key.currentState == null && frameCanStillMount) {
      binding.addPostFrameCallback((_) => callback());
      return;
    }
    callback();
  }, afterHostCommit: afterHostCommit);
}
