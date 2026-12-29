import 'dart:async';
import 'dart:io';

import '../message2call.dart';
import 'utils.dart';

/// 各同步模块是否已完成初次同步；完成后才处理和推送实时变更。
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

/// 同步服务的 WebSocket 封装，事件模型仿照浏览器 WebSocket（open/message/close/error 监听）。
///
/// 构造后在下一个事件循环自动连接。异常断开（无 close frame）先发 error 再以 1006 发 close；close 只发一次，
/// 之后不再派发任何事件。
class SyncSocket {
  final String url;
  late SocketData data;
  bool isReady = false;
  ModuleReadys? moduleReadys;
  late Msg2CallRemote remoteQueueList;
  late Msg2CallRemote remoteQueueDislike;

  /// 注册关闭回调，返回取消函数；由 client.dart 在连接时赋值。
  late void Function() Function(CloseHandler handler) onClose;

  WebSocket? _ws;
  int _readyState = WebSocket.connecting;
  bool _clientRegistered = false;
  bool _subscribed = true;
  final List<void Function()> _openListeners = [];
  final List<void Function(dynamic data)> _messageListeners = [];
  final List<void Function(int code)> _closeListeners = [];
  final List<void Function(String? message)> _errorListeners = [];

  SyncSocket(this.url) {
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
      client = HttpClient();
      final ws = await WebSocket.connect(
        url,
        headers: {'origin': origin},
        customClient: client,
      );
      _ws = ws;
      _clientRegistered = true;
      if (_subscribed) {
        _readyState = WebSocket.open;
        _dispatch(_openListeners, (l) => l());
      }
      ws.listen(
        (data) {
          if (_subscribed) _dispatch(_messageListeners, (l) => l(data));
        },
        onError: (Object err) {
          _fail(errorMessage(err));
        },
        onDone: () {
          if (!_subscribed) return;
          final code = ws.closeCode ?? 1006;
          if (code == 1006) {
            _fail('Connection closed without a close frame');
          } else {
            _readyState = WebSocket.closed;
            _emitClose(code);
          }
        },
        cancelOnError: false,
      );
    } catch (err) {
      _fail(errorMessage(err));
    } finally {
      client?.close();
    }
  }

  void _fail(String? message) {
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
  }

  void _emitError(String? message) {
    _dispatch(_errorListeners, (l) => l(message));
  }

  /// 发送消息；仍在连接中时抛出 INVALID_STATE_ERR，已关闭时静默丢弃，发送失败异步触发 error/close。
  void send(String data) {
    if (_readyState == WebSocket.connecting) {
      throw Msg2CallError('INVALID_STATE_ERR');
    }
    if (!_clientRegistered) {
      Timer.run(() => _fail('client is null'));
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
      Timer.run(() => _fail(errorMessage(err)));
    }
  }

  /// 以 [code]（默认 1000）关闭连接，重复调用无效。
  void close([int? code]) {
    if (_readyState == WebSocket.closing || _readyState == WebSocket.closed) {
      return;
    }
    _readyState = WebSocket.closing;
    final ws = _ws;
    if (!_clientRegistered || ws == null) return;
    try {
      final closed = ws.close(code ?? 1000);
      _clientRegistered = false;
      unawaited(
        closed.catchError((Object err) {
          _fail(errorMessage(err));
        }),
      );
    } catch (_) {
    }
  }
}
