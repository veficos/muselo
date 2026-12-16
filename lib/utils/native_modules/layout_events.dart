import 'dart:async';
import 'dart:io';
import 'host_frame_dispatcher.dart';
import '../songlist_commit_batch.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

final _layoutEvents = Platform.isAndroid
    ? LayoutEventDispatcher.native()
    : LayoutEventDispatcher.host();

class LayoutEventOwner {
  LayoutEventOwner(
    void Function(String event, Map<String, dynamic> payload) deliver, {
    LayoutEventDispatcher? dispatcher,
  }) : _dispatcher = dispatcher ?? _layoutEvents {
    _id = _dispatcher.add(deliver);
  }
  final LayoutEventDispatcher _dispatcher;
  late final int _id;
  bool _closed = false;
  void post(String event, Map<String, dynamic> payload) {
    if (!_closed) _dispatcher.post(_id, event, payload);
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _dispatcher.remove(_id);
  }
}

/// One owner registry per layout transport. Explicit native construction uses
/// the same codec/handler on every platform; production selects it on Android.
class LayoutEventDispatcher {
  LayoutEventDispatcher.host({void Function(Object, StackTrace)? onError})
    : _channel = null,
      _onError = onError,
      _zone = Zone.current;

  LayoutEventDispatcher.native({
    BinaryMessenger? messenger,
    void Function(Object, StackTrace)? onError,
  }) : _channel = MethodChannel(
         'com.muselo.app/layoutEvents',
         const StandardMethodCodec(),
         messenger,
       ),
       _onError = onError,
       _zone = Zone.current {
    _channel!.setMethodCallHandler(_handleCall);
  }

  final MethodChannel? _channel;
  final void Function(Object, StackTrace)? _onError;
  final Zone _zone;
  final _owners = <int, void Function(String, Map<String, dynamic>)>{};
  final _pending = <(int, String), Map<String, dynamic>>{};
  int _next = 0;
  Future<Object?> _handleCall(MethodCall call) async {
    if (call.method != 'events') throw MissingPluginException(call.method);
    return _zone.run(() {
      for (final raw in call.arguments as List) {
        final event = Map<String, dynamic>.from(raw as Map);
        _deliver(
          event['owner'] as int,
          event['event'] as String,
          Map<String, dynamic>.from(event['payload'] as Map),
        );
      }
      return null;
    });
  }

  int add(void Function(String, Map<String, dynamic>) callback) {
    final id = ++_next;
    _owners[id] = callback;
    return id;
  }

  void _deliver(int owner, String event, Map<String, dynamic> payload) {
    try {
      runSonglistNativeEventBatch(() => _owners[owner]?.call(event, payload));
    } catch (error, stack) {
      _report(error, stack);
    }
  }

  void _report(Object error, StackTrace stack) {
    final handler = _onError;
    if (handler != null) {
      handler(error, stack);
    } else if (_channel != null) {
      _zone.handleUncaughtError(error, stack);
    } else {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'host native layout event dispatcher',
          context: ErrorDescription('while dispatching a layout event'),
        ),
      );
    }
  }

  void post(int owner, String event, Map<String, dynamic> payload) {
    if (_channel != null) {
      unawaited(
        _channel.invokeMethod<void>('stage', {
          'owner': owner,
          'event': event,
          'payload': payload,
        }),
      );
      return;
    }
    _pending.remove((owner, event));
    _pending[(owner, event)] = payload;
    hostNativeFrames.postEvents(this, () {
      final batch = Map.of(_pending);
      _pending.clear();
      for (final entry in batch.entries) {
        _deliver(entry.key.$1, entry.key.$2, entry.value);
      }
    });
  }

  void remove(int owner) {
    _owners.remove(owner);
    _pending.removeWhere((key, _) => key.$1 == owner);
    if (_channel != null) {
      unawaited(_channel.invokeMethod<void>('remove', owner));
    }
  }
}
