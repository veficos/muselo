import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../models.dart';
import 'share_client.dart';
import 'smb_ntlm.dart';
import 'smb_proto.dart';

/// SMB2/3 客户端（纯 Dart），支持读取、改名移动、删除与新建目录：直连 TCP 445，NTLMv2 认证（SPNEGO 包装），
/// 支持方言 2.0.2 / 2.1 / 3.0 / 3.0.2，服务器要求时对请求签名；不支持 SMB1 与加密。
///
/// 同一连接上的请求由内部队列串行执行；播放时调用方为每个流单独建立连接。
/// 任一请求超时或连接出错后连接即作废，之后的请求都返回首次记录的错误。
class SmbClient implements ShareClient {
  final Socket _socket;
  final String _host;
  final Duration _timeout;
  late final StreamSubscription<Uint8List> _sub;

  // 接收缓冲：NetBIOS 会话帧，按 4 字节头（类型 + 24 位长度）切分消息，容量不足时倍增。
  Uint8List _rx = Uint8List(64 * 1024);
  int _rxLen = 0;

  // 消息序号 → 等待中的请求；信用（credits）决定还能发送多少请求。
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

  /// 连接、认证并连上共享 [share]。[username] 为空时先尝试匿名登录，登录失败再以 guest 账户尝试。
  /// 用户名或密码错误抛 [CloudAuthExpired]，其他失败抛 [CloudException]。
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

  /// 累积 TCP 数据并切出完整帧；只处理会话消息（类型 0），忽略 keepalive 等其他帧。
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

  /// 分发一条 SMB2 响应：按消息序号唤醒等待者，并累计服务器授予的信用。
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
    if (p == null) return; // 无人等待的消息，如 oplock break 通知
    if (r.status == statusPending && r.isAsync) {
      p.restartTimer(); // STATUS_PENDING 中间响应：重置超时，继续等最终结果
      return;
    }
    _pending.remove(r.messageId);
    p.timer?.cancel();
    p.completer.complete(r);
  }

  /// 记录连接失效，以 [e] 结束所有等待中的请求并断开连接。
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

  /// 在请求队列中串行执行 [f]。
  Future<T> _serial<T>(Future<T> Function() f) {
    final result = _queue.then((_) => f());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// 发送一条请求并等待最终响应（调用方负责串行化）。
  ///
  /// [payloadSize] 用于计算支持多信用时的 CreditCharge；可用信用低于 64 时额外多申请 64 个。
  /// 会话已建立签名密钥时，除 NEGOTIATE / SESSION_SETUP 外的请求都签名（3.x 用 AES-CMAC，2.x 用 HMAC-SHA256）。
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
    // 超时后连接状态（信用、消息序号）不可知，直接断开。
    final p = _Pending(_timeout, () => _fail(const CloudException('SMB request timed out')));
    _pending[messageId] = p;
    p.restartTimer();
    _socket.add(frame);
    return p.completer.future;
  }

  /// 串行发送一条请求。
  Future<Smb2Response> _call(int command, Uint8List body, {int payloadSize = 0}) => _serial(() => _send(command, body, payloadSize: payloadSize));

  // ---- 连接建立 ----

  /// NEGOTIATE：协商方言与能力，记录服务器的安全模式与最大读取 / 事务大小。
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
      // 只支持 SMB1 的服务器通常直接断开 SMB2 协商。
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

  /// 发送一轮 SESSION_SETUP，携带安全令牌。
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

  /// NTLMv2 两轮认证：NEGOTIATE → CHALLENGE → AUTHENTICATE。
  ///
  /// 服务器要求签名且不是 guest / 匿名会话时派生签名密钥（3.x 需要 KDF 派生，2.x 直接使用会话密钥）。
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
    // SPNEGO negState 2 为 reject。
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

  /// 取出 SESSION_SETUP 响应中的安全缓冲区。
  Uint8List _securityBuffer(Smb2Response r) {
    final b = r.body;
    return r.buffer(b.getUint16(4, Endian.little), b.getUint16(6, Endian.little));
  }

  /// TREE_CONNECT 到 `\\host\share`；共享要求加密时报错。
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

  /// LOGOFF 当前会话；无论成功与否都清除会话与签名密钥。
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

  /// CREATE 打开已有路径，返回文件 id、文件大小与属性。[dir] 为 true 要求是目录，为 false 要求不是目录。
  /// 默认只读；[access] 与 [options] 用于申请删除权限或附加 FILE_DELETE_ON_CLOSE 等创建选项；
  /// [disposition] 默认 FILE_OPEN（1），新建时传 FILE_CREATE（2，已存在则失败）。
  Future<_Handle> _open(String path, {required bool dir, int access = _readAccess, int options = 0, int disposition = 1}) async {
    final name = utf16le(path.replaceAll('/', '\\'));
    final w = LeWriter()
      ..u16(57)
      ..u8(0) // SecurityFlags
      ..u8(0) // RequestedOplockLevel: none
      ..u32(2) // ImpersonationLevel: Impersonation
      ..u64(0) // SmbCreateFlags
      ..u64(0) // Reserved
      ..u32(access)
      ..u32(0) // FileAttributes
      ..u32(7) // ShareAccess: read|write|delete
      ..u32(disposition) // CreateDisposition
      ..u32((dir ? 0x00000001 : 0x00000040) | options) // FILE_DIRECTORY_FILE / FILE_NON_DIRECTORY_FILE
      ..u16(smb2HeaderSize + 56)
      ..u16(name.length)
      ..u32(0)
      ..u32(0);
    if (name.isEmpty) {
      w.u8(0); // 共享根目录名为空，但缓冲区至少要有 1 字节
    } else {
      w.bytes(name);
    }
    final r = await _call(smb2Create, w.take());
    if (r.status != statusSuccess) throw _StatusException(path.isEmpty ? 'SMB open share root' : 'SMB open "$path"', r.status);
    final b = r.body;
    return _Handle(Uint8List.fromList(r.buffer(smb2HeaderSize + 64, 16)), b.getUint64(48, Endian.little), b.getUint32(56, Endian.little));
  }

  /// CLOSE 句柄。
  Future<void> _closeHandle(_Handle h) async {
    final w = LeWriter()
      ..u16(24)
      ..u16(0)
      ..u32(0)
      ..bytes(h.fileId);
    await _call(smb2Close, w.take());
  }

  /// 关闭句柄并忽略失败（例如连接已断开）。
  Future<void> _closeQuietly(_Handle h) async {
    if (_broken != null) return;
    try {
      await _closeHandle(h);
    } catch (_) {}
  }

  @override
  // QUERY_DIRECTORY 分页读取（每页最多 64KB），直到 STATUS_NO_MORE_FILES。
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
  // 按 [_chunkSize] 分块 READ [start, end)；到达文件末尾或读到空数据即结束。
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
            ..u8(0x50) // Padding：让数据紧跟在头部与响应固定部分之后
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

  @override
  // 带 DELETE 权限打开源文件或目录，再 SET_INFO FileRenameInformation；ReplaceIfExists 为 0，目标已存在时服务器返回 NAME_COLLISION。
  Future<void> rename(String from, String to, {bool dir = false}) async {
    final _Handle h;
    try {
      h = await _open(from, dir: dir, access: _deleteAccess);
    } on _StatusException catch (e) {
      throw CloudException(e.message);
    }
    try {
      final name = utf16le(to.replaceAll('/', '\\'));
      final info = LeWriter()
        ..u8(0) // ReplaceIfExists
        ..zeros(7)
        ..u64(0) // RootDirectory：SMB2 中必须为 0，FileName 是相对共享根的完整路径
        ..u32(name.length)
        ..bytes(name);
      final buf = info.take();
      final w = LeWriter()
        ..u16(33)
        ..u8(1) // InfoType: SMB2_0_INFO_FILE
        ..u8(10) // FileInfoClass: FileRenameInformation
        ..u32(buf.length)
        ..u16(smb2HeaderSize + 32)
        ..u16(0)
        ..u32(0) // AdditionalInformation
        ..bytes(h.fileId)
        ..bytes(buf);
      final r = await _call(smb2SetInfo, w.take());
      if (r.status == statusObjectNameCollision) throw const CloudException('file already exists');
      if (r.status != statusSuccess) throw CloudException(_StatusException('SMB rename "$from"', r.status).message);
    } finally {
      await _closeQuietly(h);
    }
  }

  @override
  // 以 FILE_DELETE_ON_CLOSE 打开再关闭，句柄全部关闭时服务器删除文件。
  Future<void> delete(String path) async {
    try {
      final h = await _open(path, dir: false, access: _deleteAccess, options: 0x00001000);
      final w = LeWriter()
        ..u16(24)
        ..u16(0)
        ..u32(0)
        ..bytes(h.fileId);
      final r = await _call(smb2Close, w.take());
      if (r.status != statusSuccess) throw _StatusException('SMB delete "$path"', r.status);
    } on _StatusException catch (e) {
      throw CloudException(e.message);
    }
  }

  @override
  // CREATE 目录，处置方式 FILE_CREATE：同名项已存在时服务器返回 NAME_COLLISION。
  Future<void> mkdir(String path) async {
    try {
      final h = await _open(path, dir: true, disposition: 2);
      await _closeQuietly(h);
    } on _StatusException catch (e) {
      if (e.status == statusObjectNameCollision) throw const CloudException('folder already exists');
      throw CloudException(e.message);
    }
  }

  @override
  // 打开目录后 SET_INFO FileDispositionInformation 标记删除，关闭句柄时生效。
  // 不用 FILE_DELETE_ON_CLOSE：Samba 对非空目录会静默忽略它，而标记删除时会明确返回 DIRECTORY_NOT_EMPTY。
  Future<void> rmdir(String path) async {
    final _Handle h;
    try {
      h = await _open(path, dir: true, access: _deleteAccess);
    } on _StatusException catch (e) {
      throw CloudException(e.message);
    }
    try {
      final w = LeWriter()
        ..u16(33)
        ..u8(1) // InfoType: SMB2_0_INFO_FILE
        ..u8(13) // FileInfoClass: FileDispositionInformation
        ..u32(1)
        ..u16(smb2HeaderSize + 32)
        ..u16(0)
        ..u32(0) // AdditionalInformation
        ..bytes(h.fileId)
        ..u8(1); // DeletePending
      final r = await _call(smb2SetInfo, w.take());
      if (r.status != statusSuccess) throw CloudException(_StatusException('SMB delete "$path"', r.status).message);
    } finally {
      await _closeQuietly(h);
    }
  }

  /// 单次 READ 的字节数：支持多信用时最多 1 MiB（且不超过可用信用 × 64 KiB），否则 64 KiB；均不超过服务器的 MaxRead。
  int _chunkSize() {
    if (!_multiCredit) return min(_maxRead, 65536);
    return max(1, min(min(_maxRead, 1024 * 1024), max(1, _credits) * 65536));
  }

  // 尽量礼貌地断开（TREE_DISCONNECT + LOGOFF，最多等 3 秒），失败也照样关闭连接。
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

/// 只读打开：FILE_READ_DATA | FILE_READ_EA | FILE_READ_ATTRIBUTES | READ_CONTROL | SYNCHRONIZE。
const _readAccess = 0x00120089;

/// 改名 / 删除用：DELETE | SYNCHRONIZE | FILE_READ_ATTRIBUTES。
const _deleteAccess = 0x00110080;

/// 已打开的文件句柄：16 字节文件 id、文件大小与属性。
class _Handle {
  final Uint8List fileId;
  final int endOfFile;
  final int attributes;
  const _Handle(this.fileId, this.endOfFile, this.attributes);
}

/// 一个等待响应的请求及其超时计时器。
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
