import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import '../models.dart';
import 'nfs_rpc.dart';
import 'nfs_xdr.dart';
import 'share_client.dart';

/// RPC 程序号（RFC 1833 / RFC 1813）。
const int _pmapProg = 100000;
const int _mountProg = 100005;
const int _nfsProg = 100003;

/// NFSv3 过程号。
const int _nfsGetattr = 1;
const int _nfsLookup = 3;
const int _nfsReadlink = 5;
const int _nfsRead = 6;
const int _nfsReaddir = 16;
const int _nfsReaddirplus = 17;
const int _nfsFsinfo = 19;

/// ftype3。
const int nf3Reg = 1;
const int nf3Dir = 2;
const int nf3Lnk = 5;

const int nfs3Ok = 0;
const int nfs3ErrStale = 70;
const int nfs3ErrBadHandle = 10001;
const int nfs3ErrNotSupp = 10004;

const int _fhMax = 64;
const int _defaultChunk = 64 * 1024;
const int _maxChunk = 1024 * 1024;
const int _maxSymlinks = 16;

const String _accessHint = 'the export may need the "insecure" option (mobile apps cannot use privileged source ports), '
    'or uid/gid lack permission';

const Map<int, String> _nfsStatusNames = {
  1: 'NFS3ERR_PERM',
  2: 'NFS3ERR_NOENT',
  5: 'NFS3ERR_IO',
  6: 'NFS3ERR_NXIO',
  13: 'NFS3ERR_ACCES',
  17: 'NFS3ERR_EXIST',
  18: 'NFS3ERR_XDEV',
  19: 'NFS3ERR_NODEV',
  20: 'NFS3ERR_NOTDIR',
  21: 'NFS3ERR_ISDIR',
  22: 'NFS3ERR_INVAL',
  27: 'NFS3ERR_FBIG',
  28: 'NFS3ERR_NOSPC',
  30: 'NFS3ERR_ROFS',
  31: 'NFS3ERR_MLINK',
  63: 'NFS3ERR_NAMETOOLONG',
  66: 'NFS3ERR_NOTEMPTY',
  69: 'NFS3ERR_DQUOT',
  70: 'NFS3ERR_STALE',
  71: 'NFS3ERR_REMOTE',
  10001: 'NFS3ERR_BADHANDLE',
  10002: 'NFS3ERR_NOT_SYNC',
  10003: 'NFS3ERR_BAD_COOKIE',
  10004: 'NFS3ERR_NOTSUPP',
  10005: 'NFS3ERR_TOOSMALL',
  10006: 'NFS3ERR_SERVERFAULT',
  10007: 'NFS3ERR_BADTYPE',
  10008: 'NFS3ERR_JUKEBOX',
};

const Map<int, String> _mountStatusNames = {
  1: 'MNT3ERR_PERM',
  2: 'MNT3ERR_NOENT',
  5: 'MNT3ERR_IO',
  13: 'MNT3ERR_ACCES',
  20: 'MNT3ERR_NOTDIR',
  22: 'MNT3ERR_INVAL',
  63: 'MNT3ERR_NAMETOOLONG',
  10004: 'MNT3ERR_NOTSUPP',
  10006: 'MNT3ERR_SERVERFAULT',
};

/// NFS 或 MOUNT 协议返回的错误状态。
class NfsStatusException extends CloudException {
  final int status;
  const NfsStatusException(this.status, super.message);

  factory NfsStatusException.nfs(int status) {
    final name = _nfsStatusNames[status] ?? 'NFS3ERR $status';
    return NfsStatusException(status, status == 1 || status == 13 ? '$name: access denied; $_accessHint' : name);
  }

  factory NfsStatusException.mount(int status) {
    final name = _mountStatusNames[status] ?? 'MNT3ERR $status';
    switch (status) {
      case 1:
      case 13:
        return NfsStatusException(status, '$name: mount denied; $_accessHint');
      case 2:
        return NfsStatusException(status, '$name: export not found');
      default:
        return NfsStatusException(status, name);
    }
  }
}

/// fattr3 中用到的字段。
class NfsAttr {
  final int type;
  final int mode;
  final int size;
  final int fileId;
  final int mtimeSeconds;
  const NfsAttr({required this.type, this.mode = 0, this.size = 0, this.fileId = 0, this.mtimeSeconds = 0});

  bool get isDir => type == nf3Dir;
  bool get isLink => type == nf3Lnk;
}

/// 解析 fattr3（RFC 1813 §2.6，固定 84 字节）。
NfsAttr readFattr3(XdrReader r) {
  final type = r.uint32();
  final mode = r.uint32();
  r.skip(12); // nlink, uid, gid
  final size = r.uint64();
  r.skip(8 + 8 + 8); // used, rdev, fsid
  final fileId = r.uint64();
  r.skip(8); // atime
  final mtime = r.uint32();
  r.skip(4 + 8); // mtime.nseconds, ctime
  return NfsAttr(type: type, mode: mode, size: size, fileId: fileId, mtimeSeconds: mtime);
}

/// post_op_attr。
NfsAttr? readPostOpAttr(XdrReader r) => r.boolean() ? readFattr3(r) : null;

/// 跳过 pre_op_attr/wcc 之外不需要的 post_op_fh3，返回句柄（若有）。
Uint8List? readPostOpFh(XdrReader r) => r.boolean() ? r.opaque(_fhMax) : null;

/// READDIR / READDIRPLUS 的一项。READDIR 结果没有属性与句柄。
class NfsDirEntry {
  final int fileId;
  final String name;
  final int cookie;
  final NfsAttr? attr;
  final Uint8List? handle;
  const NfsDirEntry({required this.fileId, required this.name, required this.cookie, this.attr, this.handle});
}

/// 一页目录结果。
class NfsDirPage {
  final Uint8List cookieVerf;
  final List<NfsDirEntry> entries;
  final bool eof;
  const NfsDirPage(this.cookieVerf, this.entries, this.eof);
}

void _checkStatus(XdrReader r) {
  final status = r.uint32();
  if (status != nfs3Ok) throw NfsStatusException.nfs(status);
}

/// 解析 READDIRPLUS3res（从状态字开始）。状态非 OK 时抛 [NfsStatusException]。
NfsDirPage parseReaddirplusReply(XdrReader r) {
  final status = r.uint32();
  readPostOpAttr(r);
  if (status != nfs3Ok) throw NfsStatusException.nfs(status);
  final verf = Uint8List.fromList(r.fixedOpaque(8));
  final entries = <NfsDirEntry>[];
  while (r.boolean()) {
    final fileId = r.uint64();
    final name = r.string(4096);
    final cookie = r.uint64();
    final attr = readPostOpAttr(r);
    final fh = readPostOpFh(r);
    entries.add(NfsDirEntry(fileId: fileId, name: name, cookie: cookie, attr: attr, handle: fh == null ? null : Uint8List.fromList(fh)));
  }
  return NfsDirPage(verf, entries, r.boolean());
}

/// 解析 READDIR3res（从状态字开始）。
NfsDirPage parseReaddirReply(XdrReader r) {
  final status = r.uint32();
  readPostOpAttr(r);
  if (status != nfs3Ok) throw NfsStatusException.nfs(status);
  final verf = Uint8List.fromList(r.fixedOpaque(8));
  final entries = <NfsDirEntry>[];
  while (r.boolean()) {
    final fileId = r.uint64();
    final name = r.string(4096);
    final cookie = r.uint64();
    entries.add(NfsDirEntry(fileId: fileId, name: name, cookie: cookie));
  }
  return NfsDirPage(verf, entries, r.boolean());
}

class _Node {
  final Uint8List fh;
  NfsAttr? attr;
  _Node(this.fh, this.attr);
}

class _ReadResult {
  final Uint8List data;
  final bool eof;
  const _ReadResult(this.data, this.eof);
}

/// 只读 NFSv3 客户端（TCP，AUTH_SYS）。路径相对于导出目录。
///
/// 挂载流程：未指定 [mountPort] 时先向端口映射器（TCP 111）查询 mountd 端口；
/// 端口映射器不可用时（如 rclone 等用户态服务器）退而直接在 NFS 端口上执行 MOUNT。
class NfsClient implements ShareClient {
  final String host;
  final int port;
  final String exportPath;
  final Duration timeout;

  /// 实际执行 MOUNT 的端口。
  final int mountPort;

  /// 挂载方式：`explicit`（调用方指定端口）、`portmapper` 或 `direct`（在 NFS 端口上挂载）。
  final String mountVia;

  /// 每次 READ 请求的字节数，由 FSINFO 的 rtpref/rtmax 决定。
  int get readChunk => _chunk;

  final RpcConnection _rpc;
  final RpcAuthSys _auth;
  final _Node _root;
  final Map<String, _Node> _cache = {};
  int _chunk = _defaultChunk;
  bool _closed = false;

  NfsClient._(this.host, this.port, this.exportPath, this.timeout, this.mountPort, this.mountVia, this._rpc, this._auth, Uint8List rootFh)
      : _root = _Node(rootFh, null);

  static Future<NfsClient> connect({
    required String host,
    int port = 2049,
    int? mountPort,
    required String exportPath,
    int uid = 65534,
    int gid = 65534,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final export = '/${exportPath.replaceAll('\\', '/').split('/').where((p) => p.isNotEmpty).join('/')}';
    final auth = RpcAuthSys(uid: uid, gid: gid, stamp: DateTime.now().millisecondsSinceEpoch ~/ 1000 & 0x7fffffff);
    late Uint8List fh;
    late int usedPort;
    late String via;
    if (mountPort != null) {
      fh = await _mount(host, mountPort, export, auth, timeout);
      usedPort = mountPort;
      via = 'explicit';
    } else {
      int? mp;
      Object? pmapError;
      try {
        mp = await _getMountPort(host, timeout < const Duration(seconds: 5) ? timeout : const Duration(seconds: 5));
        if (mp == 0) {
          mp = null;
          pmapError = const CloudException('mountd not registered');
        }
      } on CloudException catch (e) {
        pmapError = e;
      }
      if (mp != null) {
        fh = await _mount(host, mp, export, auth, timeout);
        usedPort = mp;
        via = 'portmapper';
      } else {
        try {
          fh = await _mount(host, port, export, auth, timeout);
        } on NfsStatusException {
          rethrow;
        } on CloudException catch (e) {
          throw CloudException('NFS mount service unavailable (portmapper: $pmapError; port $port: $e)');
        }
        usedPort = port;
        via = 'direct';
      }
    }
    final rpc = await RpcConnection.connect(host, port, timeout: timeout, auth: auth);
    final client = NfsClient._(host, port, export, timeout, usedPort, via, rpc, auth, fh);
    try {
      await client._fsinfo();
    } catch (_) {
      await client.close();
      rethrow;
    }
    return client;
  }

  /// PMAPPROC_GETPORT(MOUNT v3, TCP)。
  static Future<int> _getMountPort(String host, Duration timeout) async {
    final rpc = await RpcConnection.connect(host, 111, timeout: timeout);
    try {
      final args = (XdrWriter()
            ..uint32(_mountProg)
            ..uint32(3)
            ..uint32(6) // IPPROTO_TCP
            ..uint32(0))
          .takeBytes();
      final r = await rpc.call(_pmapProg, 2, 3, args);
      return _guard<int>(() => r.uint32());
    } finally {
      await rpc.close();
    }
  }

  /// MOUNTPROC3_MNT，返回导出根目录的文件句柄。
  static Future<Uint8List> _mount(String host, int port, String export, RpcAuthSys auth, Duration timeout) async {
    final rpc = await RpcConnection.connect(host, port, timeout: timeout, auth: auth);
    try {
      final r = await rpc.call(_mountProg, 3, 1, (XdrWriter()..string(export)).takeBytes());
      return _guard<Uint8List>(() {
        final status = r.uint32();
        if (status != 0) throw NfsStatusException.mount(status);
        final fh = Uint8List.fromList(r.opaque(_fhMax));
        final n = r.uint32();
        final flavors = [for (var i = 0; i < n && i < 64; i++) r.uint32()];
        if (flavors.isNotEmpty && !flavors.contains(authSys) && !flavors.contains(authNone)) {
          throw CloudException('NFS export requires unsupported security (flavors ${flavors.join(',')}, e.g. Kerberos)');
        }
        return fh;
      });
    } finally {
      await rpc.close();
    }
  }

  static T _guard<T>(T Function() parse) {
    try {
      return parse();
    } on XdrException {
      throw const CloudException('NFS: malformed reply');
    }
  }

  Future<T> _call<T>(int proc, List<int> args, T Function(XdrReader r) parse) async {
    if (_closed) throw const CloudException('connection closed');
    final r = await _rpc.call(_nfsProg, 3, proc, args);
    return _guard(() => parse(r));
  }

  Future<void> _fsinfo() async {
    try {
      final (rtmax, rtpref) = await _call(_nfsFsinfo, (XdrWriter()..opaque(_root.fh)).takeBytes(), (r) {
        final status = r.uint32();
        final attr = readPostOpAttr(r);
        if (status != nfs3Ok) throw NfsStatusException.nfs(status);
        _root.attr = attr;
        return (r.uint32(), r.uint32());
      });
      var chunk = rtpref > 0 ? rtpref : _defaultChunk;
      if (rtmax > 0) chunk = min(chunk, rtmax);
      _chunk = min(chunk, _maxChunk);
    } on NfsStatusException catch (e) {
      // FSINFO 不受支持时沿用默认块大小；权限类错误直接上报。
      if (e.status != nfs3ErrNotSupp) rethrow;
    }
    _root.attr ??= await _getattr(_root.fh);
  }

  Future<NfsAttr> _getattr(Uint8List fh) => _call(_nfsGetattr, (XdrWriter()..opaque(fh)).takeBytes(), (r) {
        _checkStatus(r);
        return readFattr3(r);
      });

  Future<_Node> _lookup(Uint8List dir, String name) async {
    final node = await _call(_nfsLookup, (XdrWriter()
          ..opaque(dir)
          ..string(name))
        .takeBytes(), (r) {
      final status = r.uint32();
      if (status != nfs3Ok) throw NfsStatusException.nfs(status);
      final fh = Uint8List.fromList(r.opaque(_fhMax));
      return _Node(fh, readPostOpAttr(r));
    });
    node.attr ??= await _getattr(node.fh);
    return node;
  }

  Future<String> _readlink(Uint8List fh) => _call(_nfsReadlink, (XdrWriter()..opaque(fh)).takeBytes(), (r) {
        final status = r.uint32();
        readPostOpAttr(r);
        if (status != nfs3Ok) throw NfsStatusException.nfs(status);
        return r.string(4096);
      });

  Future<_ReadResult> _read(Uint8List fh, int offset, int count) => _call(_nfsRead, (XdrWriter()
        ..opaque(fh)
        ..uint64(offset)
        ..uint32(count))
      .takeBytes(), (r) {
    final status = r.uint32();
    readPostOpAttr(r);
    if (status != nfs3Ok) throw NfsStatusException.nfs(status);
    final n = r.uint32();
    final eof = r.boolean();
    var data = r.opaque();
    if (data.length > n) data = Uint8List.sublistView(data, 0, n);
    return _ReadResult(data, eof);
  });

  /// 按路径解析出节点（跟随导出内的符号链接），并缓存每级句柄。
  Future<_Node> _resolve(String path) async {
    final parts = normalizeSharePath(path).split('/').where((p) => p.isNotEmpty).toList();
    var links = 0;
    var done = <String>[];
    var node = _root;
    final queue = List<String>.of(parts);
    while (queue.isNotEmpty) {
      final name = queue.removeAt(0);
      if (name.isEmpty || name == '.') continue;
      if (name == '..') {
        if (done.isEmpty) throw const CloudException('symlink points outside the export');
        done.removeLast();
        node = done.isEmpty ? _root : await _resolve(done.join('/'));
        continue;
      }
      final key = [...done, name].join('/');
      var child = _cache[key];
      if (child == null) {
        child = await _lookup(node.fh, name);
        _cache[key] = child;
      }
      if (child.attr?.isLink ?? false) {
        if (++links > _maxSymlinks) throw const CloudException('too many levels of symbolic links');
        final target = await _readlink(child.fh);
        if (target.startsWith('/')) {
          final rel = _insideExport(target);
          if (rel == null) throw const CloudException('symlink points outside the export');
          done = [];
          node = _root;
          queue.insertAll(0, rel.split('/'));
        } else {
          queue.insertAll(0, target.split('/'));
        }
        continue;
      }
      done.add(name);
      node = child;
    }
    return node;
  }

  /// 绝对路径若位于导出目录内，返回其相对路径。
  String? _insideExport(String target) {
    if (exportPath == '/') return target.substring(1);
    if (target == exportPath) return '';
    if (target.startsWith('$exportPath/')) return target.substring(exportPath.length + 1);
    return null;
  }

  /// 句柄失效（服务器重启等）时清空缓存重试一次。
  Future<T> _retryStale<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on NfsStatusException catch (e) {
      if (e.status != nfs3ErrStale && e.status != nfs3ErrBadHandle) rethrow;
      _cache.clear();
      return op();
    }
  }

  @override
  Future<List<ShareEntry>> list(String path) => _retryStale(() async {
        final dir = await _resolve(path);
        final attr = dir.attr ?? await _getattr(dir.fh);
        if (!attr.isDir) throw NfsStatusException.nfs(20);
        final base = normalizeSharePath(path);
        List<NfsDirEntry> raw;
        try {
          raw = await _readdir(dir.fh, plus: true);
        } on NfsStatusException catch (e) {
          if (e.status != nfs3ErrNotSupp) rethrow;
          raw = await _readdir(dir.fh, plus: false);
        }
        final out = <ShareEntry>[];
        for (final e in raw) {
          if (e.name == '.' || e.name == '..' || e.name.isEmpty || e.name.contains('/')) continue;
          final childPath = joinSharePath(base, e.name);
          var a = e.attr;
          final fh = e.handle;
          if (fh != null && a != null) {
            _cache[childPath] = _Node(fh, a);
          }
          try {
            if (a == null) {
              final node = fh != null ? _Node(fh, await _getattr(fh)) : await _lookup(dir.fh, e.name);
              _cache[childPath] = node;
              a = node.attr!;
            }
            if (a.isLink) a = (await _resolve(childPath)).attr!;
          } on CloudException catch (err) {
            // 无法访问或悬空链接的条目直接略过；连接级错误继续上抛。
            if (err is NfsStatusException) continue;
            if (err.message == 'symlink points outside the export' || err.message.startsWith('too many levels')) continue;
            rethrow;
          }
          if (a.type != nf3Dir && a.type != nf3Reg) continue;
          out.add(ShareEntry(e.name, isDir: a.isDir, size: a.isDir ? 0 : a.size));
        }
        return out;
      });

  Future<List<NfsDirEntry>> _readdir(Uint8List fh, {required bool plus}) async {
    final all = <NfsDirEntry>[];
    var cookie = 0;
    var verf = Uint8List(8);
    while (true) {
      final w = XdrWriter()
        ..opaque(fh)
        ..uint64(cookie)
        ..fixedOpaque(verf);
      if (plus) {
        w
          ..uint32(16 * 1024) // dircount
          ..uint32(64 * 1024); // maxcount
      } else {
        w.uint32(32 * 1024);
      }
      final page = await _call(plus ? _nfsReaddirplus : _nfsReaddir, w.takeBytes(), plus ? parseReaddirplusReply : parseReaddirReply);
      all.addAll(page.entries);
      if (page.eof) break;
      if (page.entries.isEmpty) throw const CloudException('NFS: empty directory page without eof');
      if (all.length > 1000000) throw const CloudException('NFS: directory too large');
      cookie = page.entries.last.cookie;
      verf = page.cookieVerf;
    }
    return all;
  }

  Future<_Node> _resolveFile(String path) async {
    final node = await _resolve(path);
    node.attr = await _getattr(node.fh);
    if (node.attr!.isDir) throw NfsStatusException.nfs(21);
    return node;
  }

  @override
  Future<int> size(String path) => _retryStale(() async => (await _resolveFile(path)).attr!.size);

  @override
  Stream<List<int>> read(String path, int start, int end) async* {
    if (start < 0) start = 0;
    if (end <= start) return;
    var node = await _retryStale(() => _resolveFile(path));
    var offset = start;
    var retried = false;
    while (offset < end) {
      final want = min(_chunk, end - offset);
      _ReadResult res;
      try {
        res = await _read(node.fh, offset, want);
      } on NfsStatusException catch (e) {
        if (retried || (e.status != nfs3ErrStale && e.status != nfs3ErrBadHandle)) rethrow;
        retried = true;
        _cache.clear();
        node = await _resolveFile(path);
        continue;
      }
      var data = res.data;
      if (data.length > want) data = Uint8List.sublistView(data, 0, want);
      if (data.isNotEmpty) {
        offset += data.length;
        yield data;
      }
      if (res.eof) break;
      if (data.isEmpty) throw const CloudException('NFS: empty read before eof');
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _rpc.close();
    // MOUNTPROC3_UMNT 只是通知服务器清理挂载表，失败无关紧要。
    try {
      final timeout = this.timeout < const Duration(seconds: 3) ? this.timeout : const Duration(seconds: 3);
      final rpc = await RpcConnection.connect(host, mountPort, timeout: timeout, auth: _auth);
      try {
        await rpc.call(_mountProg, 3, 3, (XdrWriter()..string(exportPath)).takeBytes());
      } finally {
        await rpc.close();
      }
    } catch (_) {}
  }
}
