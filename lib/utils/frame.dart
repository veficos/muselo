import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show GlobalKey;

/// 在下一帧开始时（transient 帧回调阶段，build 与 layout 之前）执行 [callback]，类似浏览器的 requestAnimationFrame。
/// [afterHostCommit] 为 true 时改为在该帧布局完成后执行，此时返回 -1，不可取消。
/// 普通请求返回的 id 可交给 cancelFrameCallbackWithId 取消。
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

/// 在下一帧布局完成后执行 [callback]，并确保会有这一帧。
/// 用于原版入口是 onLayout / mount 事件的适配代码，刻意与 [requestAnimationFrame] 分开。
void requestLayoutFrame(void Function() callback) {
  final binding = SchedulerBinding.instance;
  binding.addPostFrameCallback((_) => callback());
  binding.scheduleFrame();
}

/// 等 [key] 对应的子组件挂载后再执行的 [requestAnimationFrame]。
/// 原版式的 setState（如 setVisible(true)）只是安排一次 build，帧回调执行时子组件可能还没挂载；
/// 这种情况下若仍有待完成的帧，就推迟到该帧结束后执行，否则立即执行。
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
