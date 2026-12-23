import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show GlobalKey;

/// Runs [callback] at the start of the next Flutter frame (transient frame
/// callbacks, before build and layout), like a browser requestAnimationFrame.
/// With [afterHostCommit] it runs once that frame's layout is complete.
/// The returned id cancels a plain request via cancelFrameCallbackWithId.
int requestAnimationFrame(
  void Function() callback, {
  bool afterHostCommit = false,
}) {
  if (afterHostCommit) {
    requestLayoutFrame(callback);
    return -1;
  }
  return SchedulerBinding.instance.scheduleFrameCallback((_) => callback());
}

/// Flutter layout completion for adapters whose original entry was an onLayout
/// or mount event. This is deliberately separate from requestAnimationFrame.
void requestLayoutFrame(void Function() callback) {
  final binding = SchedulerBinding.instance;
  binding.addPostFrameCallback((_) => callback());
  binding.scheduleFrame();
}

/// A legacy setState (e.g. setVisible(true)) only schedules a build, so the
/// child behind [key] may not be mounted yet when the frame callback runs.
/// When [key] is not yet mounted and a Flutter frame is still pending, run
/// [callback] right after that frame. Otherwise this is [requestAnimationFrame].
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
