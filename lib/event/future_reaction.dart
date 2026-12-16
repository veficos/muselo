import 'dart:async';

/// A synchronous Promise reaction whose downstream listeners run in a new
/// microtask. Dart normally propagates consecutive Future handlers inline;
/// Hermes queues every reaction alongside Event.emit's setImmediate callbacks.
/// Use this for translated, synchronous, void-returning then/catch callbacks
/// that publish events before the next reaction reads or clears state.
///
/// This is not a general JS Promise implementation. In particular, an async
/// callback or a callback returning another Future needs explicit adoption.
Future<void> eventFutureReaction<T>(
  Future<T> source,
  void Function(T) onValue, {
  void Function(Object, StackTrace)? onError,
}) {
  final completion = Completer<void>();
  source.then<void>(
    (value) {
      try {
        onValue(value);
        completion.complete();
      } catch (error, stack) {
        completion.completeError(error, stack);
      }
    },
    onError: (Object error, StackTrace stack) {
      if (onError == null) {
        completion.completeError(error, stack);
        return;
      }
      try {
        onError(error, stack);
        completion.complete();
      } catch (error, stack) {
        completion.completeError(error, stack);
      }
    },
  );
  return completion.future;
}
