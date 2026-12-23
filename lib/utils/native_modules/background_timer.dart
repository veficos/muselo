import 'dart:async';

/// 后台计时：Dart 的事件循环不随界面帧暂停，应用在后台（前台服务播放中）时 Timer 照常触发。

Timer backgroundTimeoutMilliseconds(num milliseconds, void Function() callback) =>
    Timer(Duration(microseconds: (milliseconds * 1000).toInt()), callback);

Timer backgroundTimeout(Duration delay, void Function() callback) => Timer(delay, callback);

Timer backgroundIntervalMilliseconds(num milliseconds, void Function(Timer) callback) =>
    Timer.periodic(Duration(microseconds: (milliseconds * 1000).toInt()), callback);

/// One background deadline for the complete Future, including its body read.
Future<T> backgroundDeadline<T>(Future<T> future, Duration delay, {FutureOr<T> Function()? onTimeout}) {
  final result = Completer<T>();
  final timer = backgroundTimeout(delay, () {
    if (result.isCompleted) return;
    if (onTimeout == null) {
      result.completeError(TimeoutException('Future not completed', delay));
    } else {
      try { result.complete(onTimeout()); } catch (error, stack) { result.completeError(error, stack); }
    }
  });
  future.then((value) {
    timer.cancel();
    if (!result.isCompleted) result.complete(value);
  }, onError: (Object error, StackTrace stack) {
    timer.cancel();
    if (!result.isCompleted) result.completeError(error, stack);
  });
  return result.future;
}
