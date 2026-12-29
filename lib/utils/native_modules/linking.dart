import 'dart:async';

import 'package:flutter/services.dart';

/// 对应原版 RN Linking 的 Invariant Violation 错误（如空 URL）。
class LinkingInvariantViolation implements Exception {
  final String message;
  const LinkingInvariantViolation(this.message);
  String get name => 'Invariant Violation';
  @override
  String toString() => '$name: $message';
}

/// 对应原版 RN Linking 在 Android 上的外部链接方法。URL 原样传给 Java，
/// 由原生 openURL 实现负责 Uri.normalizeScheme，这里不做规范化。
abstract final class NativeLinking {
  static const _channel = MethodChannel('com.muselo.app/intent');
  /// 启动应用的 Intent 携带的 URL；没有时为 null。
  static Future<String?> getInitialURL() => _channel.invokeMethod<String>('getInitialURL');

  static void _validate(String url) {
    if (url.isEmpty) {
      throw const LinkingInvariantViolation('Invalid URL: cannot be empty');
    }
  }

  static Future<dynamic> canOpenURL(String url) {
    _validate(url);
    return _channel.invokeMethod<dynamic>('canOpenURL', [url]);
  }

  static Future<dynamic> openURL(String url) {
    _validate(url);
    return _channel.invokeMethod<dynamic>('openURL', [url]);
  }

  /// 先检查能否打开再打开；任一步失败都以错误结束。
  static Future<dynamic> openUrl(String url) async {
    return canOpenURL(url).then((_) => openURL(url));
  }
}

/// 应用运行中收到的 URL（新 Intent）事件。
/// 与原版 RN 一样，分发前先对监听列表做快照：回调中增删监听只影响下一个事件；同一回调重复注册算作多个独立条目。
class NativeLinkingEvents {
  final _listeners = <void Function(String)>[];
  StreamSubscription<dynamic>? _subscription;
  void Function() addUrlListener(void Function(String) listener) {
    _subscription ??= const EventChannel('com.muselo.app/intent_event')
        .receiveBroadcastStream().listen((event) {
      if (event is! Map || event['name'] != 'url') return;
      final url = event['url'] as String;
      for (final registration in List<void Function(String)>.of(_listeners)) {
        registration(url);
      }
    });
    void registration(String url) => listener(url);
    _listeners.add(registration);
    return () => _listeners.remove(registration);
  }
}

/// 全局实例。
final nativeLinkingEvents = NativeLinkingEvents();
