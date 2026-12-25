import 'dart:async';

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

  /// 监听器在微任务里执行，不能改成 Timer：初始化流程中 Future 回调发起的请求
  /// 必须排在已排队的事件（如 apiSourceUpdated）之后，否则会被该通知取消。
  void emit(String eventName, [List<dynamic> args = const []]) =>
      scheduleMicrotask(() => emitSync(eventName, args));

  void emitSync(String eventName, [List<dynamic> args = const []]) {
    final l = listeners[eventName];
    if (l == null) return;
    for (var index = 0; index < l.length; index++) {
      Function.apply(l[index], args);
    }
  }
}
