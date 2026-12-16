import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'monotonic_clock.dart';

final _timingScopeKey = Object();
final _defaultTiming = NativeTiming();

/// A runtime owns one callback registry, like the original RN JSTimers module.
/// The override changes transport/clocks, not callback or timer algorithms.
R runWithNativeTiming<R>(NativeTiming timing, R Function() body) =>
    runZoned(body, zoneValues: {_timingScopeKey: timing});

class _TimerCallback {
  const _TimerCallback(this.invoke);
  final void Function() invoke;
}

/// Original JSTimers one-shot/RAF registry over the original Android timer
/// manager. Native owns eligibility, frame cutoff and host lifecycle.
class NativeTiming {
  NativeTiming({
    BinaryMessenger? messenger,
    num Function()? wallNow,
    num Function()? performanceNow,
    void Function(Object, StackTrace)? onError,
  }) : _channel = MethodChannel(
         'com.muselo.app/timing',
         const StandardMethodCodec(),
         messenger,
       ),
       wallNow = wallNow ?? _wallNow,
       performanceNow = performanceNow ?? monotonicPerformanceNow,
       _onError = onError,
       _zone = Zone.current {
    _channel.setMethodCallHandler(_handleCall);
  }

  static NativeTiming get current =>
      Zone.current[_timingScopeKey] as NativeTiming? ?? _defaultTiming;

  static bool get isAvailable =>
      Platform.isAndroid || Zone.current[_timingScopeKey] is NativeTiming;

  static num _wallNow() => DateTime.now().millisecondsSinceEpoch;

  final MethodChannel _channel;
  final num Function() wallNow;
  final num Function() performanceNow;
  final void Function(Object, StackTrace)? _onError;
  final Zone _zone;
  final _callbacks = <int, _TimerCallback>{};
  int _nextId = 1;

  void _report(Object error, StackTrace stack) {
    final handler = _onError;
    if (handler != null) {
      handler(error, stack);
    } else {
      _zone.handleUncaughtError(error, stack);
    }
  }

  void _send(String method, List<Object?> arguments) {
    unawaited(
      _channel
          .invokeMethod<void>(method, arguments)
          .catchError(
            (Object error, StackTrace stack) => _report(error, stack),
          ),
    );
  }

  int _create(void Function() callback, num duration) {
    final id = _nextId++;
    _callbacks[id] = _TimerCallback(callback);
    _send('createTimer', [
      id.toDouble(),
      duration.toDouble(),
      wallNow().toDouble(),
      false,
    ]);
    return id;
  }

  int requestAnimationFrame(void Function(num timestamp) callback) =>
      _create(() => callback(performanceNow()), 1);

  int setTimeout(void Function() callback, num duration) =>
      _create(callback, duration == 0 || duration.isNaN ? 0 : duration);

  void clearTimeout(int? id) {
    if (id == null || _callbacks.remove(id) == null) return;
    _send('deleteTimer', [id.toDouble()]);
  }

  void cancelAnimationFrame(int? id) => clearTimeout(id);

  /// Provider completion and timer requests share one serial native ingress.
  /// Do not await the native acknowledgement: RN queues notifyTaskFinished
  /// after provider success without blocking its runtime on module/UI turns.
  Future<void> runHeadlessTask(
    Object? request,
    Future<void> Function() provider,
  ) async {
    final explicitCompletion =
        request is Map && request['completion'] == 'timing';
    final task = explicitCompletion ? request['taskId'] : request;
    if (task is! num) throw StateError('Invalid headless task start request');
    await provider();
    if (!explicitCompletion) return;
    _send('finishHeadlessTask', [task.toDouble()]);
  }

  Future<Object?> _handleCall(MethodCall call) async {
    if (call.method != 'callTimers') throw MissingPluginException(call.method);
    final raw = call.arguments;
    if (raw is! List || raw.isEmpty || raw.any((id) => id is! num)) {
      throw StateError('callTimers requires a non-empty numeric ID batch');
    }
    _zone.run(() => runWithNativeTiming(this, () => _deliver(raw.cast<num>())));
    return null;
  }

  void _deliver(List<num> ids) {
    final errors = <({Object error, StackTrace stack})>[];
    for (final id in ids) {
      final callback = _callbacks.remove(id);
      if (callback == null) continue;
      try {
        callback.invoke();
      } catch (error, stack) {
        errors.add((error: error, stack: stack));
      }
    }
    if (errors.isEmpty) return;
    for (final failure in errors.skip(1)) {
      setTimeout(
        () => Error.throwWithStackTrace(failure.error, failure.stack),
        0,
      );
    }
    _report(errors.first.error, errors.first.stack);
  }
}

class _NativeTimingTimer implements Timer {
  _NativeTimingTimer(this._owner, num duration, void Function() callback) {
    _id = _owner.setTimeout(() {
      _active = false;
      _tick = 1;
      callback();
    }, duration);
  }

  final NativeTiming _owner;
  late final int _id;
  bool _active = true;
  int _tick = 0;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() {
    _active = false;
    _owner.clearTimeout(_id);
  }
}

/// Timer-shaped owner for original setTimeout consumers. Android/native-host
/// execution uses the same native registry as RAF; the fallback is for other
/// development platforms and does not establish native timing equivalence.
Timer nativeTimeoutMilliseconds(num duration, void Function() callback) =>
    NativeTiming.isAvailable
    ? _NativeTimingTimer(NativeTiming.current, duration, callback)
    : Timer(Duration(microseconds: (duration * 1000).toInt()), callback);
