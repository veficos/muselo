import 'dart:async';
import 'microtasks.dart';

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

  /// Listeners run in a microtask: RN's setImmediate and Hermes Promise
  /// reactions share one queue. A Timer here would let an init Promise start
  /// requests before the queued apiSourceUpdated notification, which then
  /// cancels those new requests.
  void emit(String eventName, [List<dynamic> args = const []]) {
    scheduleMicrotask(() {
      try {
        emitSync(eventName, args);
      } catch (error, stack) {
        reportEventError(error, stack);
      }
    });
  }

  void emitSync(String eventName, [List<dynamic> args = const []]) {
    final l = listeners[eventName];
    if (l == null) return;
    for (var index = 0; index < l.length; index++) {
      Function.apply(l[index], args);
    }
  }
}
