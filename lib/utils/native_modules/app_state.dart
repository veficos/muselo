import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The change-event portion of RN AppState, including initial-state refresh.
/// Android Activity resume/pause is independent of Flutter's window focus.
class NativeAppState {
  NativeAppState({MethodChannel channel = const MethodChannel('com.muselo.app/appState')})
      : _channel = channel;

  final MethodChannel _channel;
  final _listeners = <void Function(String)>[];
  Future<void>? _initializing;
  String? currentState;
  bool _eventUpdated = false;
  int _readyActivityGeneration = 0;
  bool _readyEventUpdated = false;
  final _activityListeners = <void Function()>[];
  int _destroyedGeneration = 0;
  int _activityOwnerGeneration = 0;
  int _retiredGeneration = 0;
  final _retiredListeners = <void Function(int)>[];

  Future<void> initialize() => _initializing ??= _initialize();

  /// UI ownership ends on actual destruction or when a new Activity takes over.
  /// Retirement is internal; it does not synthesize a native destroy event.
  void Function() addActivityRetiredListener(void Function(int) callback) {
    _retiredListeners.add(callback);
    return () => _retiredListeners.remove(callback);
  }

  void _retireActivity(int generation) {
    if (generation <= _retiredGeneration) return;
    _retiredGeneration = generation;
    for (final listener in List<void Function(int)>.of(_retiredListeners)) {
      listener(generation);
    }
  }

  bool _acceptReadyActivity(int generation) {
    if (generation <= _destroyedGeneration || generation < _activityOwnerGeneration) return false;
    if (generation > _activityOwnerGeneration) {
      final previous = _activityOwnerGeneration;
      _activityOwnerGeneration = generation;
      if (previous > 0) _retireActivity(previous);
    }
    _readyActivityGeneration = generation;
    return true;
  }

  /// RN emits AppLaunched when each new Activity becomes ready for UI.
  /// Same-Activity resumes and Fragment reattachments do not create a launch.
  void Function() onActivityLaunch(void Function() callback) {
    var cancelled = false;
    var deliveredGeneration = 0;
    void deliver() {
      if (cancelled || currentState != 'active' ||
          _readyActivityGeneration <= deliveredGeneration) return;
      deliveredGeneration = _readyActivityGeneration;
      callback();
    }
    _activityListeners.add(deliver);
    final removeState = addChangeListener((_) => deliver());
    unawaited(initialize().then((_) => deliver()));
    deliver();
    return () {
      cancelled = true;
      removeState();
      _activityListeners.remove(deliver);
    };
  }

  Future<void> _initialize() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'appActivityDestroyed') {
        final generation = (call.arguments as Map)['activity_generation'] as int;
        if (generation <= _destroyedGeneration || generation < _activityOwnerGeneration) return;
        _destroyedGeneration = generation;
        _readyActivityGeneration = 0;
        _readyEventUpdated = true;
        _retireActivity(generation);
      } else if (call.method == 'appActivityReady') {
        _readyEventUpdated = true;
        final generation = (call.arguments as Map)['activity_generation'] as int;
        if (!_acceptReadyActivity(generation)) return;
        for (final listener in List<void Function()>.of(_activityListeners)) {
          listener();
        }
      } else if (call.method == 'appStateDidChange') {
        _eventUpdated = true;
        _emit((call.arguments as Map)['app_state'] as String);
      }
    });
    final constants = (await _channel.invokeMapMethod<String, Object?>('getConstants'))!;
    if (!_eventUpdated) currentState = constants['initialAppState'] as String;
    if (!_readyEventUpdated) {
      final generation = (constants['initialReadyActivityGeneration'] as int?) ?? 0;
      _acceptReadyActivity(generation);
    }
    unawaited(_refresh().catchError((Object error) {
      debugPrint(error.toString());
    }));
  }

  Future<void> _refresh() async {
    final state = (await _channel.invokeMapMethod<String, Object?>('getCurrentAppState'))!['app_state'] as String;
    if (!_eventUpdated && currentState != state) {
      _eventUpdated = true;
      _emit(state);
    }
  }

  void _emit(String state) {
    currentState = state;
    if (state != 'active') {
      _readyActivityGeneration = 0;
      _readyEventUpdated = true;
    }
    for (final listener in List<void Function(String)>.of(_listeners)) {
      listener(state);
    }
  }

  void Function() addChangeListener(void Function(String) listener) {
    unawaited(initialize());
    void registration(String state) => listener(state);
    _listeners.add(registration);
    return () => _listeners.remove(registration);
  }
}

final nativeAppState = NativeAppState();
