import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../models.dart';
import 'nfs_xdr.dart';

/// ONC RPC（RFC 5531）的认证方式编号。
const int authNone = 0;
const int authSys = 1;

/// AUTH_SYS 凭据（RFC 5531 附录 A）。默认以 nobody（uid/gid 65534）身份访问。
class RpcAuthSys {
  final String machineName;
  final int uid;
  final int gid;
  final List<int> gids;
  final int stamp;
  const RpcAuthSys({this.machineName = 'muselo', this.uid = 65534, this.gid = 65534, this.gids = const [], this.stamp = 0});

  /// 编码为 AUTH_SYS 凭据体（不含认证方式与长度字）。
  Uint8List encode() {
    final w = XdrWriter()
      ..uint32(stamp)
      ..string(machineName)
      ..uint32(uid)
      ..uint32(gid)
      ..uint32(gids.length);
    for (final g in gids) {
      w.uint32(g);
    }
    return w.takeBytes();
  }
}

/// 编码一条 RPC CALL 消息：调用头 + 凭据 + AUTH_NONE 校验器 + 已编码的参数。
/// [auth] 为 null 时使用 AUTH_NONE 凭据。
Uint8List encodeRpcCall({required int xid, required int prog, required int vers, required int proc, RpcAuthSys? auth, List<int> args = const []}) {
  final w = XdrWriter()
    ..uint32(xid)
    ..uint32(0) // 消息类型 CALL
    ..uint32(2) // RPC 协议版本
    ..uint32(prog)
    ..uint32(vers)
    ..uint32(proc);
  if (auth == null) {
    w
      ..uint32(authNone)
      ..opaque(const []);
  } else {
    w
      ..uint32(authSys)
      ..opaque(auth.encode());
  }
  w
    ..uint32(authNone)
    ..opaque(const []);
  w.raw(args);
  return w.takeBytes();
}

/// 解析 RPC REPLY 头，成功时返回定位到结果数据处的读取器；被拒绝或调用失败时抛 [CloudException]。
XdrReader decodeRpcReply(Uint8List record, {int? expectXid}) {
  final r = XdrReader(record);
  final xid = r.uint32();
  if (expectXid != null && xid != expectXid) throw CloudException('RPC xid mismatch');
  if (r.uint32() != 1) throw const CloudException('RPC: not a reply');
  final replyStat = r.uint32();
  if (replyStat == 0) {
    r.uint32(); // 校验器类型，忽略
    r.opaque(400);
    final accept = r.uint32();
    switch (accept) {
      case 0:
        return r;
      case 1:
        throw const CloudException('RPC: program unavailable');
      case 2:
        final lo = r.uint32();
        final hi = r.uint32();
        throw CloudException('RPC: program version mismatch ($lo-$hi)');
      case 3:
        throw const CloudException('RPC: procedure unavailable');
      case 4:
        throw const CloudException('RPC: garbage arguments');
      case 5:
        throw const CloudException('RPC: system error');
      default:
        throw CloudException('RPC: accept status $accept');
    }
  } else if (replyStat == 1) {
    final reject = r.uint32();
    if (reject == 0) {
      final lo = r.uint32();
      final hi = r.uint32();
      throw CloudException('RPC: version mismatch ($lo-$hi)');
    }
    final stat = r.uint32();
    const names = {
      1: 'AUTH_BADCRED',
      2: 'AUTH_REJECTEDCRED',
      3: 'AUTH_BADVERF',
      4: 'AUTH_REJECTEDVERF',
      5: 'AUTH_TOOWEAK',
    };
    final name = names[stat] ?? 'auth error $stat';
    // 这几类错误多半是服务器要求特权源端口（< 1024），而移动端应用无法使用，提示用户给导出加上 insecure 选项。
    if (stat == 5 || stat == 1 || stat == 2) {
      throw CloudException('RPC $name: server rejected credentials (the export may need the "insecure" option, '
          'since mobile apps cannot use privileged source ports)');
    }
    throw CloudException('RPC $name');
  }
  throw CloudException('RPC: bad reply status $replyStat');
}

/// 按记录标记（RFC 5531 §11）分片：每个片段前有 4 字节头，最高位表示最后一个片段，低 31 位为片段长度。
Uint8List encodeRecord(List<int> payload, {int maxFragment = 0x7fffffff}) {
  if (maxFragment <= 0) throw ArgumentError.value(maxFragment, 'maxFragment');
  final out = BytesBuilder(copy: false);
  var pos = 0;
  do {
    final n = min(maxFragment, payload.length - pos);
    final last = pos + n >= payload.length;
    final h = ByteData(4)..setUint32(0, (last ? 0x80000000 : 0) | n);
    out.add(h.buffer.asUint8List());
    out.add(Uint8List.fromList(payload.sublist(pos, pos + n)));
    pos += n;
  } while (pos < payload.length);
  return out.takeBytes();
}

/// 增量拆分记录标记字节流：喂入任意切分的 TCP 数据，取出完整的记录。
class RecordDecoder {
  /// 单条记录的字节上限（默认 16MB），防止异常服务器耗尽内存。
  final int maxRecord;
  RecordDecoder({this.maxRecord = 16 << 20});

  final List<Uint8List> _chunks = [];
  int _buffered = 0;
  final BytesBuilder _record = BytesBuilder(copy: false);
  int _fragmentLeft = -1; // 当前片段剩余字节数；-1 表示正在等待片段头
  bool _lastFragment = false;

  /// 喂入数据，返回本次凑齐的所有记录；格式错误或记录过大时抛 [CloudException]。
  List<Uint8List> add(List<int> data) {
    if (data.isNotEmpty) {
      _chunks.add(data is Uint8List ? data : Uint8List.fromList(data));
      _buffered += data.length;
    }
    final records = <Uint8List>[];
    while (true) {
      if (_fragmentLeft < 0) {
        if (_buffered < 4) break;
        final h = ByteData.sublistView(_take(4)).getUint32(0);
        _lastFragment = h & 0x80000000 != 0;
        _fragmentLeft = h & 0x7fffffff;
        if (_record.length + _fragmentLeft > maxRecord) throw const CloudException('RPC record too large');
      }
      if (_fragmentLeft > 0) {
        if (_buffered == 0) break;
        final n = min(_fragmentLeft, _buffered);
        _record.add(_take(n));
        _fragmentLeft -= n;
        if (_fragmentLeft > 0) break;
      }
      _fragmentLeft = -1;
      if (_lastFragment) records.add(_record.takeBytes());
    }
    return records;
  }

  /// 从缓冲的数据块中取出前 [n] 个字节（调用方保证已缓冲足够）。
  Uint8List _take(int n) {
    final out = Uint8List(n);
    var filled = 0;
    while (filled < n) {
      final c = _chunks.first;
      final k = min(n - filled, c.length);
      out.setRange(filled, filled + k, c);
      filled += k;
      if (k == c.length) {
        _chunks.removeAt(0);
      } else {
        _chunks[0] = Uint8List.sublistView(c, k);
      }
    }
    _buffered -= n;
    return out;
  }
}

/// 基于 TCP 的 ONC RPC 连接。调用在内部排队串行发送，按 XID 匹配应答。
///
/// 连接一旦出错、超时或被关闭即永久作废，之后的调用都抛出首次记录的错误。
class RpcConnection {
  final Socket _socket;
  final Duration timeout;
  final RpcAuthSys? auth;
  final RecordDecoder _decoder = RecordDecoder();
  final Map<int, Completer<Uint8List>> _pending = {};
  late final StreamSubscription<Uint8List> _sub;
  int _xid;
  Future<void> _queue = Future.value();
  Object? _closedError;

  RpcConnection._(this._socket, this.timeout, this.auth) : _xid = Random().nextInt(0x7fffffff) {
    _sub = _socket.listen(_onData, onError: (Object e) => _fail(CloudException('connection error: ${_short(e)}')), onDone: () => _fail(const CloudException('connection closed')), cancelOnError: true);
    // 写入错误也会出现在 done 上，这里吞掉以免成为未处理异常；错误由读取侧负责报告。
    _socket.done.then<void>((_) {}, onError: (_) {});
  }

  /// 建立连接（关闭 Nagle 以降低小包延迟）；失败抛 [CloudException]。
  static Future<RpcConnection> connect(String host, int port, {required Duration timeout, RpcAuthSys? auth}) async {
    try {
      final s = await Socket.connect(host, port, timeout: timeout);
      s.setOption(SocketOption.tcpNoDelay, true);
      return RpcConnection._(s, timeout, auth);
    } on SocketException catch (e) {
      throw CloudException('cannot connect to $host:$port: ${_short(e)}');
    } on TimeoutException {
      throw CloudException('connect to $host:$port timed out');
    }
  }

  bool get isClosed => _closedError != null;

  void _onData(Uint8List data) {
    List<Uint8List> records;
    try {
      records = _decoder.add(data);
    } catch (e) {
      _fail(e is CloudException ? e : CloudException('RPC framing error'));
      _socket.destroy();
      return;
    }
    for (final rec in records) {
      if (rec.length < 4) continue;
      final xid = ByteData.sublistView(rec).getUint32(0);
      _pending.remove(xid)?.complete(rec);
    }
  }

  /// 标记连接失效，并以 [error] 结束所有等待中的调用。
  void _fail(Object error) {
    _closedError ??= error;
    final waiting = _pending.values.toList();
    _pending.clear();
    for (final c in waiting) {
      if (!c.isCompleted) c.completeError(error);
    }
  }

  /// 发起一次调用，返回定位到结果数据处的读取器。
  Future<XdrReader> call(int prog, int vers, int proc, [List<int> args = const []]) {
    final result = _queue.then((_) => _send(prog, vers, proc, args));
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<XdrReader> _send(int prog, int vers, int proc, List<int> args) async {
    final closed = _closedError;
    if (closed != null) throw closed;
    _xid = (_xid + 1) & 0xffffffff;
    final xid = _xid;
    final completer = Completer<Uint8List>();
    _pending[xid] = completer;
    try {
      _socket.add(encodeRecord(encodeRpcCall(xid: xid, prog: prog, vers: vers, proc: proc, auth: auth, args: args)));
    } catch (e) {
      _pending.remove(xid);
      throw CloudException('send failed: ${_short(e)}');
    }
    Uint8List rec;
    try {
      rec = await completer.future.timeout(timeout);
    } on TimeoutException {
      _pending.remove(xid);
      // 超时后连接状态不可知，直接作废，避免之后的调用继续卡住。
      _fail(const CloudException('timeout'));
      _socket.destroy();
      throw const CloudException('timeout');
    }
    try {
      return decodeRpcReply(rec, expectXid: xid);
    } on XdrException {
      throw const CloudException('RPC: malformed reply');
    }
  }

  Future<void> close() async {
    _fail(const CloudException('connection closed'));
    try {
      await _sub.cancel();
    } catch (_) {}
    _socket.destroy();
  }
}

/// 提取简短的错误描述（优先使用操作系统错误信息）。
String _short(Object e) {
  if (e is SocketException) {
    final os = e.osError?.message;
    return os != null && os.isNotEmpty ? os : e.message;
  }
  return e.toString();
}
