import 'dart:async';

/// 同 [Future.then]，但下游在新的微任务里继续：回调中 Event.emit 排队的事件先送达，
/// 后续步骤再读取或清理状态。
Future<void> eventFutureReaction<T>(
  Future<T> source,
  void Function(T) onValue, {
  void Function(Object, StackTrace)? onError,
}) => source
    .then<void>(onValue, onError: onError)
    .whenComplete(() => Future<void>.microtask(() {}));
