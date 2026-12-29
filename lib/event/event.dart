import 'dart:async';

/// 简单的事件总线：按事件名登记监听器，参数以位置参数列表传给监听器（[Function.apply]）。
class Event {
  final Map<String, List<Function>> listeners = {};

  void on(String eventName, Function listener) {
    (listeners[eventName] ??= []).add(listener);
  }

  void off(String eventName, Function listener) {
    final l = listeners[eventName];
    if (l == null) return;
    l.remove(listener);
  }

  /// 在微任务中派发事件。不能改成 Timer：初始化流程中由 Future 回调发起的请求，
  /// 必须排在已排队的事件（如 apiSourceUpdated）之后，否则会被该通知取消。
  void emit(String eventName, [List<dynamic> args = const []]) =>
      scheduleMicrotask(() => emitSync(eventName, args));

  /// 立即同步派发事件。按下标遍历，派发过程中新增的监听器也会被调用。
  void emitSync(String eventName, [List<dynamic> args = const []]) {
    final l = listeners[eventName];
    if (l == null) return;
    for (var index = 0; index < l.length; index++) {
      Function.apply(l[index], args);
    }
  }
}
