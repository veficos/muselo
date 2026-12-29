import 'dart:async';

import '../drive.dart';
import '../models.dart';
import '../network/ftp.dart';
import '../network/nfs.dart';
import '../network/share_client.dart';
import '../network/smb.dart';

// 网络共享（SMB、NFS、FTP）。
// 在 设置 › 网络存储 中填写服务器地址和账号，直接用 Socket 连接，不经 HTTP。凭据只存本机。
// 文件 id 是共享内的相对路径：SMB 不含共享名，NFS 相对导出目录，FTP 相对登录后的目录。
// 播放、下载、读歌词都经本机中转（CloudStreamDrive）按字节区间读取。
// 改名、移动、删除与新建文件夹走浏览会话；三种协议都不会覆盖已有同名文件，改名或移动后 id 随路径变化。

const _host = 'host';
const _path = 'path';
const _user = 'username';
const _pass = 'password';
const _mountPort = 'mountPort';

const _hostField = ServerField(_host, 'network_field_host', hint: 'network_hint_host', required: true);
const _userField = ServerField(_user, 'network_field_username', hint: 'network_hint_username');
const _passField = ServerField(_pass, 'network_field_password', secure: true);

/// 解析「主机[:端口][/路径]」，允许带协议头、反斜杠和 IPv6 方括号写法。
///
/// 返回（主机, 端口, 地址里附带的路径）；带 `@` 用户信息、端口非法或主机含非法字符时抛 [CloudException]。
(String, int, String) parseServerAddress(String input, int defaultPort) {
  var s = input.trim();
  final scheme = s.indexOf('://');
  if (scheme >= 0) s = s.substring(scheme + 3);
  s = s.replaceAll('\\', '/');
  while (s.startsWith('/')) {
    s = s.substring(1);
  }
  final slash = s.indexOf('/');
  final hostPort = slash < 0 ? s : s.substring(0, slash);
  final path = slash < 0 ? '' : s.substring(slash + 1);
  if (hostPort.contains('@')) throw const CloudException('invalid address');
  String host;
  var port = defaultPort;
  if (hostPort.startsWith('[')) {
    final end = hostPort.indexOf(']');
    if (end < 0) throw const CloudException('invalid address');
    host = hostPort.substring(1, end);
    final rest = hostPort.substring(end + 1);
    if (rest.startsWith(':')) port = int.tryParse(rest.substring(1)) ?? -1;
  } else {
    final colon = hostPort.lastIndexOf(':');
    // 只有一个冒号才是「主机:端口」；多个冒号又没有方括号时，整体当作 IPv6 地址
    if (colon > 0 && hostPort.indexOf(':') == colon) {
      host = hostPort.substring(0, colon);
      port = int.tryParse(hostPort.substring(colon + 1)) ?? -1;
    } else {
      host = hostPort;
    }
  }
  if (host.isEmpty || port <= 0 || port > 65535 || RegExp(r'[\s/?#]').hasMatch(host)) throw const CloudException('invalid address');
  return (host, port, normalizeSharePath(path));
}

String _hostLabel(String host, int port, int defaultPort) {
  final h = host.contains(':') ? '[$host]' : host;
  return port == defaultPort ? h : '$h:$port';
}

/// 一个网络共享的连接参数，由登录表单生成并以 [toAuth] 的形式保存在账号凭据里。
class _Conn {
  final String scheme;
  final String host;
  final int port;

  /// SMB 为 `共享名/子目录`；NFS 为导出目录（不带开头 `/`）；FTP 为起始目录。
  final String path;
  final String username;
  final String password;
  final int? mountPort;
  const _Conn(this.scheme, this.host, this.port, this.path, this.username, this.password, this.mountPort);

  static _Conn fromAuth(String scheme, Map<String, dynamic> a) => _Conn(
    scheme,
    '${a[_host] ?? ''}',
    a['port'] is int ? a['port'] as int : int.tryParse('${a['port']}') ?? 0,
    '${a[_path] ?? ''}',
    '${a[_user] ?? ''}',
    '${a[_pass] ?? ''}',
    a[_mountPort] is int ? a[_mountPort] as int : null,
  );

  Map<String, dynamic> toAuth() => {
    _host: host,
    'port': port,
    _path: path,
    _user: username,
    _pass: password,
    if (mountPort != null) _mountPort: mountPort,
  };

  /// 把 SMB 的 [path] 拆成（共享名, 共享内目录）。
  (String, String) get smbShare {
    final i = path.indexOf('/');
    return i < 0 ? (path, '') : (path.substring(0, i), path.substring(i + 1));
  }

  /// 浏览的起点：SMB 为共享内子目录，NFS 为导出根，FTP 为填写的目录。
  String get rootId => switch (scheme) {
    'smb' => smbShare.$2,
    'nfs' => '',
    _ => path,
  };

  /// 按协议建立一个新连接。SMB 用户名可写成 `域\用户`，会拆出 domain。
  Future<ShareClient> connect() {
    switch (scheme) {
      case 'smb':
        final (share, _) = smbShare;
        var user = username, domain = '';
        final bs = user.indexOf('\\');
        if (bs > 0) {
          domain = user.substring(0, bs);
          user = user.substring(bs + 1);
        }
        return SmbClient.connect(host: host, port: port, share: share, username: user, password: password, domain: domain);
      case 'nfs':
        return NfsClient.connect(host: host, port: port, mountPort: mountPort, exportPath: '/$path');
      default:
        return FtpClient.connect(host: host, port: port, username: username, password: password);
    }
  }

  /// 账号唯一标识，形如 `scheme://user@host:port/path`。
  String get userId => '$scheme://${username.isEmpty ? '' : '$username@'}${_hostLabel(host, port, 0)}/$path';

  /// 显示名：主机（默认端口时省略端口）加路径。
  String get displayName {
    final def = switch (scheme) {
      'smb' => 445,
      'nfs' => 2049,
      _ => 21,
    };
    return '${_hostLabel(host, port, def)}${path.isEmpty ? '' : '/$path'}';
  }
}

/// 校验表单并实际连接列一次起始目录，成功后返回要保存的凭据。地址里带的路径与单独填写的路径会拼接。
Future<CloudLoginResult> _login(String scheme, int defaultPort, Map<String, String> v) async {
  final (host, port, addrPath) = parseServerAddress(v[_host] ?? '', defaultPort);
  final typed = normalizeSharePath(v[_path] ?? '');
  final path = [addrPath, typed].where((p) => p.isNotEmpty).join('/');
  if (scheme == 'smb' && path.isEmpty) throw const CloudException('share name required');
  // NFS 导出目录可以就是「/」（规范化后为空），所以只检查用户是否填过
  if (scheme == 'nfs' && path.isEmpty && (v[_path] ?? '').trim().isEmpty) throw const CloudException('export path required');
  final mount = (v[_mountPort] ?? '').trim();
  final mountPort = mount.isEmpty ? null : int.tryParse(mount);
  if (mount.isNotEmpty && (mountPort == null || mountPort <= 0 || mountPort > 65535)) throw const CloudException('invalid port');
  final conn = _Conn(scheme, host, port, path, (v[_user] ?? '').trim(), v[_pass] ?? '', mountPort);
  final client = await conn.connect();
  try {
    await client.list(conn.rootId);
  } finally {
    await client.close();
  }
  return CloudLoginResult(conn.toAuth(), userId: conn.userId, name: conn.displayName);
}

/// SMB 共享，默认端口 445。
final smbProvider = CloudProviderInfo(
  id: 'smb',
  network: true,
  login: ServerLogin(
    fields: const [
      _hostField,
      ServerField(_path, 'network_field_share', hint: 'network_hint_share', required: true),
      _userField,
      _passField,
    ],
    login: (v) => _login('smb', 445, v),
  ),
  create: (account) => ShareDrive(account, 'smb'),
);

/// NFS 导出，默认端口 2049，可单独指定 mount 端口。
final nfsProvider = CloudProviderInfo(
  id: 'nfs',
  network: true,
  login: ServerLogin(
    fields: const [
      _hostField,
      ServerField(_path, 'network_field_export', hint: 'network_hint_export', required: true),
      ServerField(_mountPort, 'network_field_mount_port', hint: 'network_hint_mount_port', number: true),
    ],
    login: (v) => _login('nfs', 2049, v),
  ),
  create: (account) => ShareDrive(account, 'nfs'),
);

/// FTP 服务器，默认端口 21。
final ftpProvider = CloudProviderInfo(
  id: 'ftp',
  network: true,
  login: ServerLogin(
    fields: const [
      _hostField,
      ServerField(_path, 'network_field_folder', hint: 'network_hint_folder'),
      _userField,
      _passField,
    ],
    login: (v) => _login('ftp', 21, v),
  ),
  create: (account) => ShareDrive(account, 'ftp'),
);

/// SMB、NFS、FTP 共用的 [CloudDrive]：浏览、读取、改名、移动、删除与文件夹管理，不支持上传。
///
/// 浏览目录复用同一个会话，空闲 20 秒后断开；每次打开文件读取都单独建连接，互不干扰。
class ShareDrive extends CloudDrive with CloudStreamDrive {
  ShareDrive(super.account, this.scheme);
  final String scheme;

  _Conn get _conn => _Conn.fromAuth(scheme, account.auth);

  @override
  String get rootId => _conn.rootId;

  ShareClient? _browse;
  Timer? _idle;

  Future<T> _withBrowse<T>(Future<T> Function(ShareClient c) action) async {
    _idle?.cancel();
    var c = _browse;
    if (c == null) {
      c = await _conn.connect();
      _browse = c;
    }
    try {
      return await action(c);
    } catch (_) {
      // 出错时会话可能已断开：丢弃它，下次重新连接
      if (identical(_browse, c)) _browse = null;
      unawaited(c.close().catchError((Object _) {}));
      rethrow;
    } finally {
      _idle = Timer(const Duration(seconds: 20), () {
        final b = _browse;
        _browse = null;
        unawaited(b?.close().catchError((Object _) {}));
      });
    }
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) => _withBrowse((c) async {
    final entries = await c.list(folderId);
    return [
      for (final e in entries)
        CloudFile(id: joinSharePath(folderId, e.name), name: e.name, isDir: e.isDir, size: e.size),
    ];
  });

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  @override
  bool get canCreateFolder => true;

  /// 校验新名称：不能为空、`.`、`..`，不能含路径分隔符或控制字符。
  static void _checkName(String name) {
    if (name.isEmpty || name.contains(RegExp(r'[/\\\x00-\x1f]')) || name == '.' || name == '..') {
      throw const CloudException('invalid name');
    }
  }

  static String _parentOf(String id) {
    final i = id.lastIndexOf('/');
    return i < 0 ? '' : id.substring(0, i);
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    _checkName(newName);
    return _moveTo(fileId, joinSharePath(_parentOf(fileId), newName));
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) =>
      _moveTo(fileId, joinSharePath(folderId, fileId.substring(fileId.lastIndexOf('/') + 1)));

  Future<String> _moveTo(String fileId, String to, {bool dir = false}) async {
    if (to == fileId) return fileId;
    await _withBrowse((c) => c.rename(fileId, to, dir: dir));
    return to;
  }

  @override
  Future<void> deleteRaw(String fileId) => _withBrowse((c) => c.delete(fileId));

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    _checkName(name);
    final id = joinSharePath(parentId, name);
    await _withBrowse((c) => c.mkdir(id));
    return id;
  }

  @override
  Future<String> renameFolderRaw(String folderId, String newName) async {
    _checkName(newName);
    if (folderId.isEmpty) throw const CloudException('invalid path');
    return _moveTo(folderId, joinSharePath(_parentOf(folderId), newName), dir: true);
  }

  // 不能移到自身或自己的子孙目录下。
  @override
  Future<String> moveFolderRaw(String folderId, String parentId) async {
    if (folderId.isEmpty || parentId == folderId || parentId.startsWith('$folderId/')) {
      throw const CloudException('cannot move a folder into itself');
    }
    return _moveTo(folderId, joinSharePath(parentId, folderId.substring(folderId.lastIndexOf('/') + 1)), dir: true);
  }

  // 协议只能删空目录，所以先递归删光内容再删目录本身；指向目录的符号链接只删链接。
  @override
  Future<void> deleteFolderRaw(String folderId) async {
    if (folderId.isEmpty) throw const CloudException('invalid path');
    await _withBrowse((c) => _deleteTree(c, folderId));
  }

  static Future<void> _deleteTree(ShareClient c, String dir) async {
    for (final e in await c.list(dir)) {
      final p = joinSharePath(dir, e.name);
      if (e.isDir && !e.link) {
        await _deleteTree(c, p);
      } else {
        await c.delete(p);
      }
    }
    await c.rmdir(dir);
  }

  /// 新建连接读取文件；返回的 [CloudStream] 关闭时一并关闭连接。
  @override
  Future<CloudStream> openRaw(String fileId) async {
    final c = await _conn.connect();
    try {
      final size = await c.size(fileId);
      return CloudStream(size, (start, end) => c.read(fileId, start, end), c.close);
    } catch (_) {
      await c.close().catchError((Object _) {});
      rethrow;
    }
  }
}
