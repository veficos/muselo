import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 复刻原版 RN AppState 的状态变化事件（含启动时的初始状态刷新），并跟踪 Android Activity 的生命周期。
/// 状态来自 Android Activity 的 resume / pause，与 Flutter 的窗口焦点无关。
///
/// 每个 Activity 有递增的 generation：新 Activity 就绪会让旧的「退役」，销毁事件只接受不早于当前所有者的 generation，
/// 以免旧 Activity 的迟到事件影响新 Activity。
class NativeAppState {
  NativeAppState({MethodChannel channel = const MethodChannel('com.muselo.app/appState')})
      : _channel = channel;

  final MethodChannel _channel;
  final _listeners = <void Function(String)>[];
  Future<void>? _initializing;
  /// 当前状态，如 'active'、'background'；初始化完成前为 null。
  String? currentState;
  bool _eventUpdated = false;
  int _readyActivityGeneration = 0;
  bool _readyEventUpdated = false;
  final _activityListeners = <void Function()>[];
  int _destroyedGeneration = 0;
  int _activityOwnerGeneration = 0;
  int _retiredGeneration = 0;
  final _retiredListeners = <void Function(int)>[];

  /// 注册通道回调并读取初始状态；只执行一次。
  Future<void> initialize() => _initializing ??= _initialize();

  /// 监听 Activity 退役：Activity 真正销毁，或被新 Activity 接管时，它对界面的所有权结束，回调收到其 generation。
  /// 退役只是内部概念，不会伪造原生的销毁事件。返回取消监听的函数。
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

  /// 每个新 Activity 就绪且应用处于 active 时回调一次（对应原版 RN 的 AppLaunched）。
  /// 同一个 Activity 的 resume、Fragment 重新挂载都不算新的启动。返回取消监听的函数。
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
    // 初始化期间若已收到事件，以事件为准，不再用初始常量覆盖。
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

  /// 监听状态变化，返回取消监听的函数；首次调用会触发初始化。
  void Function() addChangeListener(void Function(String) listener) {
    unawaited(initialize());
    void registration(String state) => listener(state);
    _listeners.add(registration);
    return () => _listeners.remove(registration);
  }
}

/// 全局实例。
final nativeAppState = NativeAppState();
