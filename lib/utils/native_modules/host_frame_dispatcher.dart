import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Development adapter for the engine's timer/event producers. Android uses
/// ReactChoreographer; this host path runs due timer callbacks and staged native
/// layout events at the frame entrance, before Flutter commits widgets.
/// Timer and layout producer order matches their registration in this engine.
final hostNativeFrames = HostNativeFrameDispatcher();

class HostNativeFrameDispatcher {
  final _timers = <int, void Function()>{};
  final _events = <Object, void Function()>{};
  int _next = 0;
  bool _scheduled = false;
  int postTimer(void Function() callback) {
    final id = ++_next;
    _timers[id] = callback;
    _schedule();
    return id;
  }

  void cancelTimer(int id) => _timers.remove(id);
  void postEvents(Object producer, void Function() callback) {
    _events[producer] = callback;
    _schedule();
  }

  void _invoke(void Function() callback) {
    try {
      callback();
    } catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(
        exception: error, stack: stack, library: 'host native frame dispatcher',
        context: ErrorDescription('while dispatching a frame callback'),
      ));
    }
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _scheduled = false;
      final timerIds = _timers.keys.toList();
      final events = Map.of(_events);
      _events.clear();
      for (final id in timerIds) {
        final callback = _timers.remove(id);
        if (callback != null) _invoke(callback);
      }
      for (final callback in events.values) {
        _invoke(callback);
      }
    });
  }
}

class HostFrameTimeout implements Timer {
  HostFrameTimeout(num milliseconds, void Function() callback) {
    _eligibility = Timer(
      Duration(microseconds: (milliseconds * 1000).toInt()),
      () {
        _frameId = hostNativeFrames.postTimer(() {
          if (!_active) return;
          _active = false;
          _tick = 1;
          callback();
        });
      },
    );
  }
  late final Timer _eligibility;
  int? _frameId;
  bool _active = true;
  int _tick = 0;
  @override
  bool get isActive => _active;
  @override
  int get tick => _tick;
  @override
  void cancel() {
    _active = false;
    _eligibility.cancel();
    if (_frameId != null) hostNativeFrames.cancelTimer(_frameId!);
  }
}
