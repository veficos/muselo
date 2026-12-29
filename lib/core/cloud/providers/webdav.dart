import 'dart:convert';


import '../../../utils/mini_xml.dart';
import '../drive.dart';
import '../http.dart';
import '../models.dart';

// WebDAV（Nextcloud、群晖、AList/rclone 的 WebDAV 等）。
// PROPFIND 列目录，GET 直接下载（带 Basic 认证头），MKCOL/PUT 用于上传歌单备份，MOVE/DELETE 用于改名、移动和删除。凭据只存本机。
// 文件 id 是相对于填写地址的路径：不带首尾 `/`，也不做 URL 编码。

const _url = 'url';
const _user = 'username';
const _pass = 'password';

/// 规范化用户输入的服务器地址：缺协议时补 `http://`，去掉查询串，保证路径以 `/` 结尾。
///
/// 非 http(s)、没有主机或带 userinfo 的地址抛 [CloudException]。
Uri parseWebdavBase(String input) {
  var s = input.trim();
  if (!s.contains('://')) s = 'http://$s';
  final u = Uri.tryParse(s);
  if (u == null || (u.scheme != 'http' && u.scheme != 'https') || u.host.isEmpty || u.userInfo.isNotEmpty) {
    throw const CloudException('invalid address');
  }
  final path = u.path.endsWith('/') ? u.path : '${u.path}/';
  return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null, path: path);
}

/// 用户名和密码都为空时不发送认证头（匿名访问）。
Map<String, String> _authHeader(String user, String pass) =>
    user.isEmpty && pass.isEmpty ? const {} : {'Authorization': 'Basic ${base64.encode(utf8.encode('$user:$pass'))}'};

/// 把相对路径拼到 [base] 后面并逐段 URL 编码；[dir] 为 true 时补上结尾 `/`。
Uri webdavUrl(Uri base, String path, {bool dir = false}) {
  final segs = path.split('/').where((p) => p.isNotEmpty).map(Uri.encodeComponent).join('/');
  final s = '${base.toString()}$segs${dir && segs.isNotEmpty ? '/' : ''}';
  return Uri.parse(s);
}

const _propfindBody =
    '<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getcontentlength/></d:prop></d:propfind>';

/// 解析 PROPFIND 207 多状态响应，返回 [folderId] 目录的直接子项（不含目录自身）。
///
/// href 可能是完整 URL 或绝对路径，统一解码后去掉 [base] 的路径前缀得到相对 id；只采用状态为 200 的 propstat。
/// XML 无法解析时抛 [CloudException]。
List<CloudFile> parsePropfind(String xmlText, Uri base, String folderId) {
  final MiniXmlElement doc;
  try {
    doc = parseMiniXml(xmlText);
  } on FormatException {
    throw const CloudException('invalid WebDAV response');
  }
  final basePath = Uri.decodeFull(base.path);
  final out = <CloudFile>[];
  final seen = <String>{};
  for (final resp in [if (doc.localName == 'response') doc, ...doc.named('response')]) {
    final hrefEl = resp.named('href').firstOrNull;
    if (hrefEl == null) continue;
    var href = hrefEl.innerText.trim();
    final abs = Uri.tryParse(href);
    if (abs != null && abs.hasScheme) href = abs.path;
    var decoded = href;
    try {
      decoded = Uri.decodeComponent(href);
    } on ArgumentError {
      // 含非法转义时保留原文
    }
    if (!decoded.startsWith(basePath)) continue;
    var rel = decoded.substring(basePath.length);
    while (rel.endsWith('/')) {
      rel = rel.substring(0, rel.length - 1);
    }
    if (rel == folderId || rel.isEmpty) continue;
    // 某些服务器在 Depth: 1 下也会返回更深的条目，只保留直接子项
    final parent = rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '';
    if (parent != folderId || !seen.add(rel)) continue;
    final ok = resp.named('propstat').where((ps) {
      final status = ps.named('status').firstOrNull?.innerText ?? '';
      return status.isEmpty || status.contains(' 200');
    });
    var isDir = false;
    var size = 0;
    for (final ps in ok) {
      for (final e in ps.descendants) {
        if (e.localName == 'collection') isDir = true;
        if (e.localName == 'getcontentlength') size = int.tryParse(e.innerText.trim()) ?? size;
      }
    }
    out.add(CloudFile(id: rel, name: rel.substring(rel.lastIndexOf('/') + 1), isDir: isDir, size: size));
  }
  return out;
}

/// 对目录发 Depth: 1 的 PROPFIND；401/403 视为凭据错误抛 [CloudAuthExpired]。
Future<List<CloudFile>> _propfind(Uri base, Map<String, String> auth, String folderId) async {
  final r = await cloudRequest(
    'PROPFIND',
    webdavUrl(base, folderId, dir: true).toString(),
    headers: {...auth, 'Depth': '1'},
    bytes: utf8.encode(_propfindBody),
    contentType: 'application/xml; charset=utf-8',
  );
  if (r.status == 401 || r.status == 403) throw const CloudAuthExpired('WebDAV: unauthorized');
  if (r.status != 207 && !r.ok) throw CloudException('WebDAV: HTTP ${r.status}');
  return parsePropfind(r.text, base, folderId);
}

/// WebDAV 的来源描述：地址 + 可选用户名密码登录，支持备份。
final webdavProvider = CloudProviderInfo(
  id: 'webdav',
  network: true,
  supportsBackup: true,
  login: ServerLogin(
    fields: const [
      ServerField(_url, 'network_field_url', hint: 'network_hint_webdav', required: true),
      ServerField(_user, 'network_field_username', hint: 'network_hint_username'),
      ServerField(_pass, 'network_field_password', secure: true),
    ],
    login: (v) async {
      final base = parseWebdavBase(v[_url] ?? '');
      final user = (v[_user] ?? '').trim(), pass = v[_pass] ?? '';
      // 认证失败时抛出的 CloudAuthExpired 会被登录页显示为「用户名或密码不正确」
      await _propfind(base, _authHeader(user, pass), '');
      final label = '${base.host}${base.hasPort ? ':${base.port}' : ''}${base.path == '/' ? '' : base.path.replaceAll(RegExp(r'/$'), '')}';
      return CloudLoginResult(
        {_url: base.toString(), _user: user, _pass: pass},
        userId: '${user.isEmpty ? '' : '$user@'}$base',
        name: Uri.decodeFull(label),
      );
    },
  ),
  create: WebdavDrive.new,
);

/// WebDAV 的 [CloudDrive] 实现，根目录 id 为空串。下载链接不过期，直接带 Basic 认证头访问。
class WebdavDrive extends CloudDrive {
  WebdavDrive(super.account);

  Uri get _base => parseWebdavBase('${account.auth[_url]}');
  Map<String, String> get _auth => _authHeader('${account.auth[_user] ?? ''}', '${account.auth[_pass] ?? ''}');

  @override
  String get rootId => '';

  @override
  Future<List<CloudFile>> listRaw(String folderId) => _propfind(_base, _auth, folderId);

  @override
  Future<CloudLink> linkRaw(String fileId) async => CloudLink(webdavUrl(_base, fileId).toString(), headers: _auth);

  String _join(String parent, String name) => parent.isEmpty ? name : '$parent/$name';

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final id = _join(parentId, name);
    final r = await cloudRequest('MKCOL', webdavUrl(_base, id, dir: true).toString(), headers: _auth);
    if (r.status == 401) throw const CloudAuthExpired();
    // MKCOL 返回 405 表示目录已存在，视为成功
    if (!r.ok && r.status != 405) throw CloudException('WebDAV: HTTP ${r.status}');
    return id;
  }

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  String _parent(String id) => id.contains('/') ? id.substring(0, id.lastIndexOf('/')) : '';

  String _name(String id) => id.substring(id.lastIndexOf('/') + 1);

  /// MOVE 到新路径 [dest] 并返回它；`Overwrite: F` 让服务器在目标已存在时回 412 而不是覆盖。
  // 目录的地址带结尾 `/`，部分服务器（如 nginx）对不带 `/` 的目录 MOVE/DELETE 返回 409 或重定向。
  Future<String> _moveTo(String fileId, String dest, {bool dir = false}) async {
    if (dest == fileId) return fileId;
    final r = await cloudRequest('MOVE', webdavUrl(_base, fileId, dir: dir).toString(),
        headers: {..._auth, 'Destination': webdavUrl(_base, dest, dir: dir).toString(), 'Overwrite': 'F'});
    if (r.status == 401) throw const CloudAuthExpired();
    if (r.status == 412) throw const CloudException('file already exists');
    if (!r.ok) throw CloudException('WebDAV: HTTP ${r.status}');
    return dest;
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    // 名字里的 `/` 会被当成路径分隔符，变成移动到子目录
    if (newName.isEmpty || newName.contains('/') || newName == '.' || newName == '..') throw const CloudException('invalid name');
    return _moveTo(fileId, _join(_parent(fileId), newName));
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) => _moveTo(fileId, _join(folderId, _name(fileId)));

  @override
  Future<void> deleteRaw(String fileId) => _delete(fileId);

  @override
  Future<void> deleteFolderRaw(String folderId) => _delete(folderId, dir: true);

  @override
  Future<String> renameFolderRaw(String folderId, String newName) async {
    if (newName.isEmpty || newName.contains('/') || newName == '.' || newName == '..') throw const CloudException('invalid name');
    return _moveTo(folderId, _join(_parent(folderId), newName), dir: true);
  }

  @override
  Future<String> moveFolderRaw(String folderId, String parentId) => _moveTo(folderId, _join(parentId, _name(folderId)), dir: true);

  Future<void> _delete(String fileId, {bool dir = false}) async {
    final r = await cloudRequest('DELETE', webdavUrl(_base, fileId, dir: dir).toString(), headers: _auth);
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException('WebDAV: HTTP ${r.status}');
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final r = await cloudRequest('PUT', webdavUrl(_base, _join(parentId, name)).toString(),
        headers: _auth, bytes: bytes, contentType: 'application/octet-stream', timeout: const Duration(minutes: 2));
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException('WebDAV: HTTP ${r.status}');
  }
}
