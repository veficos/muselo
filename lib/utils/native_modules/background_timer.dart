import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../legacy_string.dart';

class _Callback {
  final void Function() callback;
  final num timeout;
  final bool interval;
  _Callback(this.callback, this.timeout, this.interval);
}

/// The locked react-native-background-timer JS registry over its original
/// Android module. Clearing removes the callback, not the native Handler task.
class NativeBackgroundTimer {
  NativeBackgroundTimer({BinaryMessenger? messenger})
      : _channel = MethodChannel('com.muselo.app/backgroundTimer', const StandardMethodCodec(), messenger),
        _events = EventChannel('com.muselo.app/backgroundTimer_event', const StandardMethodCodec(), messenger) {
    _ensureListening();
  }

  final MethodChannel _channel;
  final EventChannel _events;
  StreamSubscription<dynamic>? _subscription;
  final _callbacks = <String, _Callback>{};
  int _uniqueId = 0;

  void _ensureListening() {
    if (_subscription != null) return;
    _call('addListener', ['backgroundTimer.timeout']);
    _subscription = _events.receiveBroadcastStream().listen((event) {
      if (event is! Map) return;
      if (event['name'] == 'backgroundTimer.timeout') {
        final key = legacyString(event['data']);
        final target = _callbacks[key];
        if (target == null) return;
        if (target.interval) {
          _call('setTimeout', [event['data'], target.timeout]);
        } else {
          _callbacks.remove(key);
        }
        target.callback();
      }
    });
  }

  void _call(String method, [List<dynamic> args = const []]) =>
      unawaited(_channel.invokeMethod<void>(method, args));

  int _set(void Function() callback, num timeout, bool interval) {
    _ensureListening();
    final id = ++_uniqueId;
    _callbacks['$id'] = _Callback(callback, timeout, interval);
    _call('setTimeout', [id, timeout]);
    return id;
  }

  int setTimeout(void Function() callback, num timeout) => _set(callback, timeout, false);
  int setInterval(void Function() callback, num timeout) => _set(callback, timeout, true);
  void clearTimeout(dynamic id) => _callbacks.remove(legacyString(id));

  Timer timer(num milliseconds, void Function() callback) =>
      _NativeTimer(this, milliseconds, (_) => callback(), false);
  Timer periodic(num milliseconds, void Function(Timer) callback) =>
      _NativeTimer(this, milliseconds, callback, true);
}

class _NativeTimer implements Timer {
  _NativeTimer(this.owner, num milliseconds, void Function(Timer) callback, bool periodic) {
    void fire() {
      _tick++;
      if (!periodic) _active = false;
      callback(this);
    }
    _id = periodic ? owner.setInterval(fire, milliseconds) : owner.setTimeout(fire, milliseconds);
  }
  final NativeBackgroundTimer owner;
  late final int _id;
  bool _active = true;
  int _tick = 0;
  @override bool get isActive => _active;
  @override int get tick => _tick;
  @override void cancel() { _active = false; owner.clearTimeout(_id); }
}

final _native = NativeBackgroundTimer();

/// Keep fractions until the original Java double-to-long conversion.
Timer backgroundTimeoutMilliseconds(num milliseconds, void Function() callback) =>
    Platform.isAndroid ? _native.timer(milliseconds, callback)
        : Timer(Duration(microseconds: (milliseconds * 1000).toInt()), callback);

/// Android follows the original module; other platforms retain Dart scheduling.
Timer backgroundTimeout(Duration delay, void Function() callback) => Platform.isAndroid
    ? _native.timer(delay.inMicroseconds / 1000, callback)
    : Timer(delay, callback);

/// Preserve the JS division result through the Android double-to-long boundary.
Timer backgroundIntervalMilliseconds(num milliseconds, void Function(Timer) callback) =>
    Platform.isAndroid ? _native.periodic(milliseconds, callback)
        : Timer.periodic(Duration(microseconds: (milliseconds * 1000).toInt()), callback);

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
