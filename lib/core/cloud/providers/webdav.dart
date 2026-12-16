import 'dart:convert';

import 'package:xml/xml.dart';

import '../drive.dart';
import '../http.dart';
import '../models.dart';

/// WebDAV（Nextcloud、群晖、AList/rclone 的 WebDAV 等）：PROPFIND 列目录，GET 直接下载（带 Basic 认证头），
/// PUT/MKCOL 上传歌单备份。文件 id 为相对于填写地址的路径（不带首尾 `/`，未编码）。凭据只存本机。

const _url = 'url';
const _user = 'username';
const _pass = 'password';

/// 规范化服务器地址：补全协议、去掉查询串，确保以 `/` 结尾。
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

Map<String, String> _authHeader(String user, String pass) =>
    user.isEmpty && pass.isEmpty ? const {} : {'Authorization': 'Basic ${base64.encode(utf8.encode('$user:$pass'))}'};

/// 相对路径 → 完整地址（逐段编码）
Uri webdavUrl(Uri base, String path, {bool dir = false}) {
  final segs = path.split('/').where((p) => p.isNotEmpty).map(Uri.encodeComponent).join('/');
  final s = '${base.toString()}$segs${dir && segs.isNotEmpty ? '/' : ''}';
  return Uri.parse(s);
}

const _propfindBody =
    '<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getcontentlength/></d:prop></d:propfind>';

/// 解析 PROPFIND 多状态响应，返回目录下的条目（排除目录自身）。[folderPath] 为请求目录的绝对路径（已解码）。
List<CloudFile> parsePropfind(String xmlText, Uri base, String folderId) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xmlText);
  } on XmlException {
    throw const CloudException('invalid WebDAV response');
  }
  final basePath = Uri.decodeFull(base.path);
  final out = <CloudFile>[];
  final seen = <String>{};
  for (final resp in doc.descendants.whereType<XmlElement>().where((e) => e.localName == 'response')) {
    final hrefEl = resp.descendants.whereType<XmlElement>().where((e) => e.localName == 'href').firstOrNull;
    if (hrefEl == null) continue;
    var href = hrefEl.innerText.trim();
    final abs = Uri.tryParse(href);
    if (abs != null && abs.hasScheme) href = abs.path;
    var decoded = href;
    try {
      decoded = Uri.decodeComponent(href);
    } on ArgumentError {
      // 非法转义：按原文
    }
    if (!decoded.startsWith(basePath)) continue;
    var rel = decoded.substring(basePath.length);
    while (rel.endsWith('/')) {
      rel = rel.substring(0, rel.length - 1);
    }
    if (rel == folderId || rel.isEmpty) continue;
    // 只取直接子项
    final parent = rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '';
    if (parent != folderId || !seen.add(rel)) continue;
    final ok = resp.descendants.whereType<XmlElement>().where((e) => e.localName == 'propstat').where((ps) {
      final status = ps.descendants.whereType<XmlElement>().where((e) => e.localName == 'status').firstOrNull?.innerText ?? '';
      return status.isEmpty || status.contains(' 200');
    });
    var isDir = false;
    var size = 0;
    for (final ps in ok) {
      for (final e in ps.descendants.whereType<XmlElement>()) {
        if (e.localName == 'collection') isDir = true;
        if (e.localName == 'getcontentlength') size = int.tryParse(e.innerText.trim()) ?? size;
      }
    }
    out.add(CloudFile(id: rel, name: rel.substring(rel.lastIndexOf('/') + 1), isDir: isDir, size: size));
  }
  return out;
}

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
      // 认证失败抛 CloudAuthExpired，由登录页换成「用户名或密码不正确」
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
    // 405：已存在
    if (!r.ok && r.status != 405) throw CloudException('WebDAV: HTTP ${r.status}');
    return id;
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final r = await cloudRequest('PUT', webdavUrl(_base, _join(parentId, name)).toString(),
        headers: _auth, bytes: bytes, contentType: 'application/octet-stream', timeout: const Duration(minutes: 2));
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException('WebDAV: HTTP ${r.status}');
  }
}
