import 'dart:async';

import 'package:flutter/services.dart';

class LinkingInvariantViolation implements Exception {
  final String message;
  const LinkingInvariantViolation(this.message);
  String get name => 'Invariant Violation';
  @override
  String toString() => '$name: $message';
}

/// RN Linking's Android outgoing URL methods. Pass the original string to Java;
/// Android Uri.normalizeScheme is applied by the original openURL implementation.
abstract final class NativeLinking {
  static const _channel = MethodChannel('com.muselo.app/intent');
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

  static Future<dynamic> openUrl(String url) async {
    return canOpenURL(url).then((_) => openURL(url));
  }
}

/// RN snapshots registrations before dispatch: removals/additions during one
/// callback affect the next event, and repeated callbacks are separate entries.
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

final nativeLinkingEvents = NativeLinkingEvents();
