import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../models.dart';
import 'share_client.dart';
import 'smb_ntlm.dart';
import 'smb_proto.dart';

/// 只读的 SMB2/3 客户端（纯 Dart）：直连 TCP 445，NTLMv2 认证（SPNEGO 包装），
/// 方言 2.0.2 / 2.1 / 3.0 / 3.0.2，服务器要求时对请求签名；不支持 SMB1 与加密。
///
/// 同一连接上的请求由内部队列串行执行；播放时调用方为每个流单独建立连接。
class SmbClient implements ShareClient {
  final Socket _socket;
  final String _host;
  final Duration _timeout;
  late final StreamSubscription<Uint8List> _sub;

  // 接收缓冲：按 4 字节长度前缀切分消息。
  Uint8List _rx = Uint8List(64 * 1024);
  int _rxLen = 0;

  final Map<int, _Pending> _pending = {};
  int _messageId = 0;
  int _credits = 1;
  Future<void> _queue = Future.value();
  CloudException? _broken;
  bool _closed = false;

  int _dialect = 0;
  int _serverSecurityMode = 0;
  bool _multiCredit = false;
  int _maxRead = 65536;
  int _maxTransact = 65536;

  int _sessionId = 0;
  int _treeId = 0;
  Uint8List? _signingKey;

  SmbClient._(this._socket, this._host, this._timeout) {
    _sub = _socket.listen(_onData, onError: (Object _) => _fail(const CloudException('SMB connection lost')), onDone: () {
      _fail(const CloudException('SMB connection closed by server'));
    });
  }

  /// 协商出的方言（如 0x0302），用于诊断。
  int get dialect => _dialect;

  /// 当前会话是否对请求签名。
  bool get signing => _signingKey != null;

  /// 连接、认证并连上共享 [share]。[username] 为空时先匿名，再以 guest 账户尝试。
  static Future<SmbClient> connect({
    required String host,
    int port = 445,
    required String share,
    String username = '',
    String password = '',
    String domain = '',
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final Socket socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
    } on SocketException catch (e) {
      throw CloudException('SMB connect to $host:$port failed: ${e.osError?.message ?? e.message}');
    }
    socket.setOption(SocketOption.tcpNoDelay, true);
    final client = SmbClient._(socket, host, timeout);
    try {
      await client._negotiate();
      if (username.isNotEmpty) {
        await client._sessionSetup(username, password, domain);
        await client._treeConnect(share);
      } else {
        try {
          await client._sessionSetup('', '', '');
          await client._treeConnect(share);
        } on _StatusException catch (e) {
          if (!isLogonFailureStatus(e.status)) rethrow;
          if (client._sessionId != 0) await client._logoff();
          await client._sessionSetup('guest', '', '');
          await client._treeConnect(share);
        }
      }
      return client;
    } catch (e) {
      client._destroy();
      if (e is _StatusException && isLogonFailureStatus(e.status)) throw CloudAuthExpired('SMB login failed: ${ntStatusName(e.status)}');
      if (e is CloudException) throw CloudException(e.message);
      throw CloudException('SMB error: $e');
    }
  }

  // ---- 传输 ----

  void _onData(Uint8List data) {
    if (_rxLen + data.length > _rx.length) {
      var n = _rx.length * 2;
      while (n < _rxLen + data.length) {
        n *= 2;
      }
      _rx = Uint8List(n)..setRange(0, _rxLen, _rx);
    }
    _rx.setRange(_rxLen, _rxLen + data.length, data);
    _rxLen += data.length;
    var p = 0;
    while (_rxLen - p >= 4) {
      final len = (_rx[p + 1] << 16) | (_rx[p + 2] << 8) | _rx[p + 3];
      if (_rxLen - p - 4 < len) break;
      final type = _rx[p];
      final msg = Uint8List.fromList(Uint8List.sublistView(_rx, p + 4, p + 4 + len));
      p += 4 + len;
      if (type == 0) _dispatch(msg);
    }
    if (p > 0) {
      _rx.setRange(0, _rxLen - p, _rx, p);
      _rxLen -= p;
    }
  }

  void _dispatch(Uint8List msg) {
    if (msg.length >= 4 && msg[0] == 0xff && msg[1] == 0x53 && msg[2] == 0x4d && msg[3] == 0x42) {
      _fail(const CloudException('SMB server only speaks SMB1, which is not supported'));
      return;
    }
    if (msg.length >= 4 && msg[0] == 0xfd && msg[1] == 0x53) {
      _fail(const CloudException('SMB server requires encryption, which is not supported'));
      return;
    }
    final r = Smb2Response.parse(msg);
    if (r == null) return;
    _credits += r.creditResponse;
    final p = _pending[r.messageId];
    if (p == null) return; // 如 oplock break 通知
    if (r.status == statusPending && r.isAsync) {
      p.restartTimer(); // 中间响应，等最终结果
      return;
    }
    _pending.remove(r.messageId);
    p.timer?.cancel();
    p.completer.complete(r);
  }

  void _fail(CloudException e) {
    _broken ??= e;
    final pending = _pending.values.toList();
    _pending.clear();
    for (final p in pending) {
      p.timer?.cancel();
      if (!p.completer.isCompleted) p.completer.completeError(e);
    }
    _socket.destroy();
  }

  void _destroy() {
    _closed = true;
    _fail(const CloudException('SMB connection closed'));
    _sub.cancel();
  }

  /// 串行执行 [f]。
  Future<T> _serial<T>(Future<T> Function() f) {
    final result = _queue.then((_) => f());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// 发送一条请求并等待最终响应。[payloadSize] 用于计算多信用请求的 CreditCharge。
  Future<Smb2Response> _send(int command, Uint8List body, {int payloadSize = 0, bool useTree = true}) {
    final broken = _broken;
    if (broken != null) return Future.error(CloudException(broken.message));
    final charge = _multiCredit ? max(1, (max(payloadSize, 1) - 1) ~/ 65536 + 1) : 0;
    final consumed = max(1, charge);
    final messageId = _messageId;
    _messageId += consumed;
    _credits -= consumed;
    final creditRequest = consumed + (_credits < 64 ? 64 : 0);
    final sign = _signingKey != null && command != smb2Negotiate && command != smb2SessionSetup;
    final header = smb2Header(
      command: command,
      messageId: messageId,
      creditCharge: charge,
      creditRequest: creditRequest,
      flags: sign ? smb2FlagSigned : 0,
      treeId: useTree ? _treeId : 0,
      sessionId: _sessionId,
    );
    final msg = Uint8List(header.length + body.length)
      ..setRange(0, header.length, header)
      ..setRange(header.length, header.length + body.length, body);
    if (sign) {
      final key = _signingKey!;
      final sig = _dialect >= smbDialect300 ? aesCmac(key, msg) : hmacSha256(key, msg);
      msg.setRange(48, 64, sig);
    }
    final frame = Uint8List(4 + msg.length)
      ..[1] = (msg.length >> 16) & 0xff
      ..[2] = (msg.length >> 8) & 0xff
      ..[3] = msg.length & 0xff
      ..setRange(4, 4 + msg.length, msg);
    // 超时后连接状态不可知（信用、消息序号），直接断开。
    final p = _Pending(_timeout, () => _fail(const CloudException('SMB request timed out')));
    _pending[messageId] = p;
    p.restartTimer();
    _socket.add(frame);
    return p.completer.future;
  }

  Future<Smb2Response> _call(int command, Uint8List body, {int payloadSize = 0}) => _serial(() => _send(command, body, payloadSize: payloadSize));

  // ---- 连接建立 ----

  Future<void> _negotiate() async {
    final w = LeWriter()
      ..u16(36)
      ..u16(smbDialects.length)
      ..u16(smb2SigningEnabled)
      ..u16(0)
      ..u32(smb2GlobalCapLargeMtu);
    final rnd = Random.secure();
    w.bytes(List.generate(16, (_) => rnd.nextInt(256))); // ClientGuid
    w.u64(0); // ClientStartTime
    for (final d in smbDialects) {
      w.u16(d);
    }
    final Smb2Response r;
    try {
      r = await _call(smb2Negotiate, w.take());
    } on CloudException catch (e) {
      if (e.message.contains('closed')) throw const CloudException('SMB negotiate failed: server closed the connection (SMB1-only servers are not supported)');
      rethrow;
    }
    if (r.status != statusSuccess) throw _StatusException('SMB negotiate', r.status);
    final b = r.body;
    _serverSecurityMode = b.getUint16(2, Endian.little);
    _dialect = b.getUint16(4, Endian.little);
    if (!smbDialects.contains(_dialect)) throw CloudException('SMB server chose unsupported dialect 0x${_dialect.toRadixString(16)}');
    final caps = b.getUint32(24, Endian.little);
    _maxTransact = b.getUint32(28, Endian.little);
    _maxRead = b.getUint32(32, Endian.little);
    _multiCredit = _dialect != smbDialect202 && caps & smb2GlobalCapLargeMtu != 0;
  }

  Future<Smb2Response> _sessionSetupRound(Uint8List token) {
    final w = LeWriter()
      ..u16(25)
      ..u8(0) // Flags
      ..u8(smb2SigningEnabled)
      ..u32(0) // Capabilities
      ..u32(0) // Channel
      ..u16(smb2HeaderSize + 24)
      ..u16(token.length)
      ..u64(0) // PreviousSessionId
      ..bytes(token);
    return _call(smb2SessionSetup, w.take());
  }

  Future<void> _sessionSetup(String user, String password, String domain) async {
    _sessionId = 0;
    _signingKey = null;
    final r1 = await _sessionSetupRound(spnegoInit(ntlmNegotiateMessage()));
    if (r1.status != statusMoreProcessingRequired) throw _StatusException('SMB session setup', r1.status);
    _sessionId = r1.sessionId;
    final reply = parseSpnegoReply(_securityBuffer(r1));
    final challenge = reply.token == null ? null : NtlmChallenge.parse(reply.token!);
    if (challenge == null) throw const CloudException('SMB session setup failed: bad NTLM challenge');
    final auth = ntlmAuthenticateMessage(challenge, user: user, password: password, domain: domain);
    final r2 = await _sessionSetupRound(spnegoResponse(auth.message));
    if (r2.status != statusSuccess) {
      _sessionId = 0;
      throw _StatusException('SMB session setup', r2.status);
    }
    final spnego = parseSpnegoReply(_securityBuffer(r2));
    if (spnego.state == 2) {
      _sessionId = 0;
      throw _StatusException('SMB session setup', statusLogonFailure);
    }
    final flags = r2.body.getUint16(2, Endian.little);
    if (flags & smb2SessionFlagEncryptData != 0) throw const CloudException('SMB server requires encryption, which is not supported');
    final guest = flags & (smb2SessionFlagIsGuest | smb2SessionFlagIsNull) != 0;
    final key = auth.sessionKey;
    if (_serverSecurityMode & smb2SigningRequired != 0 && !guest && key != null) {
      _signingKey = _dialect >= smbDialect300 ? smb30SigningKey(key) : key;
    }
  }

  Uint8List _securityBuffer(Smb2Response r) {
    final b = r.body;
    return r.buffer(b.getUint16(4, Endian.little), b.getUint16(6, Endian.little));
  }

  Future<void> _treeConnect(String share) async {
    final path = utf16le('\\\\$_host\\$share');
    final w = LeWriter()
      ..u16(9)
      ..u16(0)
      ..u16(smb2HeaderSize + 8)
      ..u16(path.length)
      ..bytes(path);
    final r = await _call(smb2TreeConnect, w.take());
    if (r.status != statusSuccess) {
      if (r.status == statusAccessDenied) throw _StatusException('SMB share access', r.status);
      throw _StatusException('SMB share "$share"', r.status);
    }
    _treeId = r.treeId;
    final shareFlags = r.body.getUint32(4, Endian.little);
    if (shareFlags & smb2ShareFlagEncryptData != 0) throw const CloudException('SMB share requires encryption, which is not supported');
  }

  Future<void> _logoff() async {
    final w = LeWriter()
      ..u16(4)
      ..u16(0);
    try {
      await _call(smb2Logoff, w.take());
    } finally {
      _sessionId = 0;
      _signingKey = null;
    }
  }

  // ---- 文件操作 ----

  /// CREATE（只读打开）。[dir] 为 true 要求目录，false 要求非目录。
  Future<_Handle> _open(String path, {required bool dir}) async {
    final name = utf16le(path.replaceAll('/', '\\'));
    final w = LeWriter()
      ..u16(57)
      ..u8(0) // SecurityFlags
      ..u8(0) // RequestedOplockLevel: none
      ..u32(2) // ImpersonationLevel: Impersonation
      ..u64(0) // SmbCreateFlags
      ..u64(0) // Reserved
      ..u32(0x00120089) // FILE_READ_DATA|FILE_READ_EA|FILE_READ_ATTRIBUTES|READ_CONTROL|SYNCHRONIZE
      ..u32(0) // FileAttributes
      ..u32(7) // ShareAccess: read|write|delete
      ..u32(1) // CreateDisposition: FILE_OPEN
      ..u32(dir ? 0x00000001 : 0x00000040) // FILE_DIRECTORY_FILE / FILE_NON_DIRECTORY_FILE
      ..u16(smb2HeaderSize + 56)
      ..u16(name.length)
      ..u32(0)
      ..u32(0);
    if (name.isEmpty) {
      w.u8(0); // 缓冲区至少 1 字节
    } else {
      w.bytes(name);
    }
    final r = await _call(smb2Create, w.take());
    if (r.status != statusSuccess) throw _StatusException(path.isEmpty ? 'SMB open share root' : 'SMB open "$path"', r.status);
    final b = r.body;
    return _Handle(Uint8List.fromList(r.buffer(smb2HeaderSize + 64, 16)), b.getUint64(48, Endian.little), b.getUint32(56, Endian.little));
  }

  Future<void> _closeHandle(_Handle h) async {
    final w = LeWriter()
      ..u16(24)
      ..u16(0)
      ..u32(0)
      ..bytes(h.fileId);
    await _call(smb2Close, w.take());
  }

  /// 关闭句柄，忽略失败（连接已断等）。
  Future<void> _closeQuietly(_Handle h) async {
    if (_broken != null) return;
    try {
      await _closeHandle(h);
    } catch (_) {}
  }

  @override
  Future<List<ShareEntry>> list(String path) async {
    final h = await _open(path, dir: true);
    try {
      final out = <ShareEntry>[];
      final outLen = min(_maxTransact, 65536);
      var first = true;
      while (true) {
        final w = LeWriter()
          ..u16(33)
          ..u8(1) // FileDirectoryInformation
          ..u8(first ? 0x01 : 0x00) // RESTART_SCANS
          ..u32(0)
          ..bytes(h.fileId)
          ..u16(smb2HeaderSize + 32)
          ..u16(2)
          ..u32(outLen)
          ..bytes(utf16le('*'));
        first = false;
        final r = await _call(smb2QueryDirectory, w.take(), payloadSize: outLen);
        if (r.status == statusNoMoreFiles) break;
        if (r.status != statusSuccess) throw _StatusException('SMB list "$path"', r.status);
        final b = r.body;
        final entries = parseFileDirectoryInformation(r.buffer(b.getUint16(2, Endian.little), b.getUint32(4, Endian.little)));
        if (entries.isEmpty) break;
        for (final e in entries) {
          if (e.name == '.' || e.name == '..') continue;
          out.add(ShareEntry(e.name, isDir: e.isDir, size: e.isDir ? 0 : e.size));
        }
      }
      return out;
    } on _StatusException catch (e) {
      throw CloudException(e.message);
    } finally {
      await _closeQuietly(h);
    }
  }

  @override
  Future<int> size(String path) async {
    try {
      final h = await _open(path, dir: false);
      await _closeQuietly(h);
      return h.endOfFile;
    } on _StatusException catch (e) {
      throw CloudException(e.message);
    }
  }

  @override
  Stream<List<int>> read(String path, int start, int end) async* {
    if (end <= start) return;
    final _Handle h;
    try {
      h = await _open(path, dir: false);
    } on _StatusException catch (e) {
      throw CloudException(e.message);
    }
    try {
      var offset = start;
      while (offset < end) {
        final r = await _serial(() {
          final want = min(_chunkSize(), end - offset);
          final w = LeWriter()
            ..u16(49)
            ..u8(0x50) // Padding：数据紧跟头部与响应固定部分
            ..u8(0)
            ..u32(want)
            ..u64(offset)
            ..bytes(h.fileId)
            ..u32(0) // MinimumCount
            ..u32(0) // Channel
            ..u32(0) // RemainingBytes
            ..u16(0)
            ..u16(0)
            ..u8(0);
          return _send(smb2Read, w.take(), payloadSize: want);
        });
        if (r.status == statusEndOfFile) break;
        if (r.status != statusSuccess && r.status != statusBufferOverflow) throw CloudException(_StatusException('SMB read "$path"', r.status).message);
        final b = r.body;
        final data = r.buffer(b.getUint8(2), b.getUint32(4, Endian.little));
        if (data.isEmpty) break;
        final n = min(data.length, end - offset);
        offset += n;
        yield n == data.length ? data : Uint8List.sublistView(data, 0, n);
      }
    } finally {
      await _closeQuietly(h);
    }
  }

  /// 单次 READ 的字节数：支持多信用时最多 1 MiB（受可用信用限制），否则 64 KiB。
  int _chunkSize() {
    if (!_multiCredit) return min(_maxRead, 65536);
    return max(1, min(min(_maxRead, 1024 * 1024), max(1, _credits) * 65536));
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_broken == null) {
      try {
        await _serial(() async {
          if (_treeId != 0) {
            final w = LeWriter()
              ..u16(4)
              ..u16(0);
            await _send(smb2TreeDisconnect, w.take());
            _treeId = 0;
          }
          if (_sessionId != 0) {
            final w = LeWriter()
              ..u16(4)
              ..u16(0);
            await _send(smb2Logoff, w.take());
            _sessionId = 0;
          }
        }).timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    _fail(const CloudException('SMB connection closed'));
    await _sub.cancel();
  }
}

class _Handle {
  final Uint8List fileId;
  final int endOfFile;
  final int attributes;
  const _Handle(this.fileId, this.endOfFile, this.attributes);
}

class _Pending {
  final Completer<Smb2Response> completer = Completer();
  final Duration timeout;
  final void Function() onTimeout;
  Timer? timer;
  _Pending(this.timeout, this.onTimeout);

  void restartTimer() {
    timer?.cancel();
    timer = Timer(timeout, onTimeout);
  }
}

/// 带 NT 状态码的失败；对外统一转换成 [CloudException] / [CloudAuthExpired]。
class _StatusException extends CloudException {
  final int status;
  _StatusException(String what, this.status) : super('$what failed: ${ntStatusName(status)}');
}
