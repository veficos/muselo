import 'dart:async';
import 'package:flutter/services.dart';
import '../event/microtasks.dart';
import 'legacy_error.dart';

/// Cancellation follows RN TaskQueue callback identity, including repeated calls.
class InteractionTaskHandle {
  InteractionTaskHandle._(this._cancel);
  final void Function() _cancel;
  void cancel() => _cancel();
}

/// The callback-task path used by the app's RN InteractionManager consumer.
/// Handles are committed together in RN's setImmediate microtask batch.
class InteractionTaskQueue {
  InteractionTaskQueue(this.scheduleImmediate);
  final void Function(void Function()) scheduleImmediate;
  final _active = <int>{}, _added = <int>{}, _removed = <int>{};
  final _tasks = <FutureOr<void> Function()>[];
  int _next = 0;
  bool _scheduled = false;

  int createHandle() {
    _schedule();
    final handle = ++_next;
    _added.add(handle);
    return handle;
  }

  void clearHandle(int handle) {
    if (handle == 0)
      throw ArgumentError(
        'InteractionManager: Must provide a handle to clear.',
      );
    _schedule();
    _added.remove(handle);
    _removed.add(handle);
  }

  InteractionTaskHandle runAfterInteractions(FutureOr<void> Function() task) {
    _schedule();
    _tasks.add(task);
    return InteractionTaskHandle._(
      () => _tasks.removeWhere((queued) => identical(queued, task)),
    );
  }

  Never _taskError(Object error, StackTrace stack) {
    final message = error is LegacyError
        ? error.message
        : error is PlatformException
        ? error.message ?? error.toString()
        : error.toString();
    Error.throwWithStackTrace(
      LegacyError(
        'TaskQueue: Error with task : $message',
        name: error is LegacyError ? error.name : 'Error',
      ),
      stack,
    );
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleImmediate(() {
      _scheduled = false;
      _active.addAll(_added);
      _active.removeAll(_removed);
      if (_active.isEmpty) {
        while (_tasks.isNotEmpty) {
          final task = _tasks.removeAt(0);
          try {
            final result = task();
            if (result is Future<void>) result.catchError(_taskError);
          } catch (error, stack) {
            _taskError(error, stack);
          }
        }
      }
      _added.clear();
      _removed.clear();
    });
  }
}

final interactionTasks = InteractionTaskQueue((callback) {
  scheduleMicrotask(() {
    try {
      callback();
    } catch (error, stack) {
      reportEventError(error, stack);
    }
  });
});
InteractionTaskHandle runAfterInteractions(FutureOr<void> Function() task) =>
    interactionTasks.runAfterInteractions(task);
