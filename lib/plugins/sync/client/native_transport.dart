import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

/// Android uses the original RN module and OkHttp; other platforms use the
/// dart:io WebSocket in `SyncSocket`.
@visibleForTesting
bool syncNativeTransportEnabled = Platform.isAndroid;
bool get usesNativeSyncTransport => syncNativeTransportEnabled;

class NativeSyncTransport {
  static const _channel = MethodChannel('com.muselo.app/syncWebSocket');
  static const _eventChannel = EventChannel(
    'com.muselo.app/syncWebSocket_event',
  );
  static final _events = _eventChannel.receiveBroadcastStream();
  static int _nextId = 0;
  final int _id = _nextId++;
  late final StreamSubscription<dynamic> _subscription;

  NativeSyncTransport(
    String url,
    void Function(Map<dynamic, dynamic>) receive,
  ) {
    _subscription = _events.listen((event) {
      if (event is Map && event['id'] == _id) receive(event);
    });
    _invoke('connect', [
      url,
      null,
      {'headers': <String, String>{}},
      _id,
    ]);
  }

  void _invoke(String method, List<dynamic> arguments) {
    unawaited(_channel.invokeMethod<void>(method, arguments));
  }

  void send(String data) => _invoke('send', [data, _id]);
  void close(int code) => _invoke('close', [code, '', _id]);
  void unsubscribe() => unawaited(_subscription.cancel());
}
