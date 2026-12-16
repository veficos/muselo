import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../message2call.dart';
import 'utils.dart';
import 'native_transport.dart';

class ModuleReadys {
  bool list = false;
  bool dislike = false;
}

class SocketData {
  final KeyInfo keyInfo;
  final UrlInfo urlInfo;
  SocketData({required this.keyInfo, required this.urlInfo});
}

typedef CloseHandler = FutureOr<void> Function(Object err);

class SyncSocket {
  final String url;
  late SocketData data;
  bool isReady = false;
  ModuleReadys? moduleReadys;
  late Msg2CallRemote remoteQueueList;
  late Msg2CallRemote remoteQueueDislike;

  /// 注册关闭回调，返回取消函数
  late void Function() Function(CloseHandler handler) onClose;

  WebSocket? _ws;
  NativeSyncTransport? _native;
  int _readyState = WebSocket.connecting;
  bool _nativeClientRegistered = false;
  bool _subscribed = true;
  final List<void Function()> _openListeners = [];
  final List<void Function(dynamic data)> _messageListeners = [];
  final List<void Function(int code)> _closeListeners = [];
  final List<void Function(String? message)> _errorListeners = [];

  SyncSocket(this.url) {
    if (usesNativeSyncTransport) {
      _native = NativeSyncTransport(url, _nativeEvent);
      return;
    }
    Timer.run(_connect);
  }

  void addOpenListener(void Function() l) {
    if (!_openListeners.contains(l)) _openListeners.add(l);
  }

  void addMessageListener(void Function(dynamic data) l) {
    if (!_messageListeners.contains(l)) _messageListeners.add(l);
  }

  void addCloseListener(void Function(int code) l) {
    if (!_closeListeners.contains(l)) _closeListeners.add(l);
  }

  void addErrorListener(void Function(String? message) l) {
    if (!_errorListeners.contains(l)) _errorListeners.add(l);
  }

  void _nativeEvent(Map<dynamic, dynamic> event) {
    if (!_subscribed) return;
    switch (event['name']) {
      case 'websocketOpen':
        _readyState = WebSocket.open;
        _dispatch(_openListeners, (l) => l());
      case 'websocketMessage':
        final data = event['type'] == 'binary'
            ? base64Decode(event['data'] as String)
            : event['data'];
        _dispatch(_messageListeners, (l) => l(data));
      case 'websocketClosed':
        _readyState = WebSocket.closed;
        _emitClose((event['code'] as num).toInt());
      case 'websocketFailed':
        _nativeFailure(event['message'] as String?);
    }
  }

  void _dispatch<T>(List<T> listeners, void Function(T) call) {
    for (var i = 0; i < listeners.length; i++) {
      try {
        call(listeners[i]);
      } catch (_) {}
    }
  }

  Future<void> _connect() async {
    HttpClient? client;
    try {
      final uri = Uri.parse(url);
      final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
      final origin =
          '${uri.scheme == 'wss' ? 'https' : 'http'}://$host${uri.hasPort ? ':${uri.port}' : ''}';
      client = HttpClient()..userAgent = 'okhttp/4.9.2';
      final ws = await WebSocket.connect(
        url,
        headers: {'origin': origin},
        customClient: client,
      );
      _ws = ws;
      _nativeClientRegistered = true;
      if (_subscribed) {
        _readyState = WebSocket.open;
        _dispatch(_openListeners, (l) => l());
      }
      ws.listen(
        (data) {
          if (_subscribed) _dispatch(_messageListeners, (l) => l(data));
        },
        onError: (Object err) {
          _nativeFailure(errorMessage(err));
        },
        onDone: () {
          if (!_subscribed) return;
          final code = ws.closeCode ?? 1006;
          if (code == 1006) {
            _nativeFailure('Connection closed without a close frame');
          } else {
            _readyState = WebSocket.closed;
            _emitClose(code);
          }
        },
        cancelOnError: false,
      );
    } catch (err) {
      _nativeFailure(errorMessage(err));
    } finally {
      client?.close();
    }
  }

  void _nativeFailure(String? message) {
    if (!_subscribed) return;
    _readyState = WebSocket.closed;
    _emitError(message);
    _emitClose(1006);
  }

  bool _closeEmitted = false;
  void _emitClose(int code) {
    if (_closeEmitted) return;
    _closeEmitted = true;
    _dispatch(_closeListeners, (l) => l(code));
    _subscribed = false;
    _native?.unsubscribe();
  }

  void _emitError(String? message) {
    _dispatch(_errorListeners, (l) => l(message));
  }

  void send(String data) {
    if (_readyState == WebSocket.connecting) {
      throw Msg2CallError('INVALID_STATE_ERR');
    }
    final native = _native;
    if (native != null) {
      native.send(data);
      return;
    }
    if (!_nativeClientRegistered) {
      Timer.run(() => _nativeFailure('client is null'));
      return;
    }
    final ws = _ws!;
    if (ws.readyState == WebSocket.closing ||
        ws.readyState == WebSocket.closed) {
      return;
    }
    try {
      ws.add(data);
    } catch (err) {
      Timer.run(() => _nativeFailure(errorMessage(err)));
    }
  }

  void close([int? code]) {
    if (_readyState == WebSocket.closing || _readyState == WebSocket.closed) {
      return;
    }
    _readyState = WebSocket.closing;
    final native = _native;
    if (native != null) {
      native.close(code ?? 1000);
      return;
    }
    final ws = _ws;
    if (!_nativeClientRegistered || ws == null) return;
    try {
      final closed = ws.close(code ?? 1000);
      _nativeClientRegistered = false;
      unawaited(
        closed.catchError((Object err) {
          _nativeFailure(errorMessage(err));
        }),
      );
    } catch (_) {
    }
  }
}
