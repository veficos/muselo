import 'dart:async';

// 后台计时（替代原版的原生后台计时器）：Dart 事件循环不随界面帧暂停，应用在后台（前台服务播放中）时 Timer 照常触发。

/// [milliseconds] 毫秒（可为小数）后执行一次 [callback]。
Timer backgroundTimeoutMilliseconds(num milliseconds, void Function() callback) =>
    Timer(Duration(microseconds: (milliseconds * 1000).toInt()), callback);

Timer backgroundTimeout(Duration delay, void Function() callback) => Timer(delay, callback);

/// 每隔 [milliseconds] 毫秒执行一次 [callback]。
Timer backgroundIntervalMilliseconds(num milliseconds, void Function(Timer) callback) =>
    Timer.periodic(Duration(microseconds: (milliseconds * 1000).toInt()), callback);

/// 给整个 [future] 设一个截止时间（例如包括读取响应体在内的完整请求）。
/// 超时后用 [onTimeout] 的结果完成，没有 [onTimeout] 时抛 [TimeoutException]；[future] 之后的结果被忽略。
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
