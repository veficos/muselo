import 'dart:async';

/// 与 [Future.then] 相同，但完成后再让出一个微任务：回调中通过 Event.emit 排队的事件会先送达，
/// 之后的步骤再读取或清理状态。
Future<void> eventFutureReaction<T>(
  Future<T> source,
  void Function(T) onValue, {
  void Function(Object, StackTrace)? onError,
}) => source
    .then<void>(onValue, onError: onError)
    .whenComplete(() => Future<void>.microtask(() {}));
