import 'dart:async';

final _scopeKey = Object();

/// Shared identity for the application runtime, inherited by child zones.
Object? get eventRuntimeScope => Zone.current[_scopeKey];

/// RN drains setImmediate/Promise callbacks before scheduling reports for
/// exceptions thrown by an immediate callback. Track the application's whole
/// microtask turn, including Future callbacks and nested microtasks, so a
/// callback queued after a throwing Event can still create its timers first.
///
/// This zone does not install an error handler or intercept timers. The binding,
/// runApp and platform callbacks must all be initialized inside this scope.
R runWithEventMicrotasks<R>(R Function() body) {
  if (Zone.current[_scopeKey] != null) return body();
  final scope = _EventMicrotasks();
  return runZoned(
    body,
    zoneValues: {_scopeKey: scope},
    zoneSpecification: ZoneSpecification(
      scheduleMicrotask: (self, parent, zone, callback) {
        scope.pending++;
        parent.scheduleMicrotask(zone, () {
          try {
            callback();
          } finally {
            scope.pending--;
            if (scope.pending == 0) scope.reportErrors();
          }
        });
      },
    ),
  );
}

void reportEventError(Object error, StackTrace stack) {
  final scope = Zone.current[_scopeKey] as _EventMicrotasks?;
  if (scope == null) {
    Timer.run(() => Error.throwWithStackTrace(error, stack));
    return;
  }
  scope.errors.add((zone: Zone.current, error: error, stack: stack));
}

class _EventMicrotasks {
  int pending = 0;
  final errors = <({Zone zone, Object error, StackTrace stack})>[];

  void reportErrors() {
    if (errors.isEmpty) return;
    final batch = List.of(errors);
    errors.clear();
    for (final entry in batch) {
      entry.zone.run(() {
        Timer.run(() => Error.throwWithStackTrace(entry.error, entry.stack));
      });
    }
  }
}
