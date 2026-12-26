import 'dart:convert';
import 'dart:math';

import '../drive.dart';
import '../http.dart';
import '../models.dart';

// Google 云端硬盘（Drive API v3）。
// 需要在 Google Cloud 控制台创建「桌面应用」类型的 OAuth 客户端（client id + client secret）。
// Google 禁止在内嵌网页中登录，所以授权页用系统浏览器打开，回调到本机 127.0.0.1 的随机端口。
//
// 根目录列出「我的云端硬盘」，并附加「与我共享」「共享云端硬盘」两个虚拟文件夹。
// 共享云端硬盘中的文件夹 id 形如 `<drive_id>|<folder_id>`，因为列目录时必须同时带上盘 id。
const _envClientId = String.fromEnvironment('MUSELO_GOOGLE_CLIENT_ID');
const _envClientSecret = String.fromEnvironment('MUSELO_GOOGLE_CLIENT_SECRET');
const _api = 'https://www.googleapis.com/drive/v3';
const _upload = 'https://www.googleapis.com/upload/drive/v3';
const _tokenUrl = 'https://oauth2.googleapis.com/token';
const _folderMime = 'application/vnd.google-apps.folder';
const _shortcutMime = 'application/vnd.google-apps.shortcut';
const _sharedRoot = 'shared';
const _drivesRoot = 'drives';
const _fileFields = 'nextPageToken,files(id,name,mimeType,size,shortcutDetails)';

/// 开发者应用参数，只来自编译时 `--dart-define`。
const _config = <String, String>{clientIdField: _envClientId, clientSecretField: _envClientSecret};

/// Google 云端硬盘的来源描述：系统浏览器 OAuth + PKCE，支持备份。
final googleDriveProvider = CloudProviderInfo(
  id: 'google',
  supportsBackup: true,
  config: _config,
  requiredConfig: const [clientIdField, clientSecretField],
  login: OAuthLogin(
    systemBrowser: true,
    authorizeUrl: (cfg, state, pkce) => Uri.parse('https://accounts.google.com/o/oauth2/v2/auth').replace(
      queryParameters: {
        'client_id': cfg[clientIdField]!,
        'redirect_uri': cfg[redirectUriField]!,
        'response_type': 'code',
        'scope': 'https://www.googleapis.com/auth/drive',
        'state': state,
        'code_challenge': pkce.challenge,
        'code_challenge_method': 'S256',
        // offline + consent 组合保证每次授权都会下发 refresh token
        'access_type': 'offline',
        'prompt': 'consent',
      },
    ),
    exchange: (cfg, code, pkce) async {
      final auth = await _token(cfg, {
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': cfg[redirectUriField]!,
        'code_verifier': pkce.verifier,
      });
      final r = await cloudRequest(
        'GET',
        '$_api/about',
        query: {'fields': 'user(permissionId,displayName,emailAddress)'},
        headers: {'Authorization': 'Bearer ${auth['accessToken']}'},
      );
      if (!r.ok) throw CloudException(_error(r));
      final user = r.map['user'];
      final id = str(dig(user, ['permissionId']));
      if (id.isEmpty) throw const CloudException('no user id');
      return CloudLoginResult(auth, userId: id, name: str(dig(user, ['displayName']) ?? dig(user, ['emailAddress'])));
    },
  ),
  create: (a) => GoogleDrive(a, _config),
);

String _error(CloudResponse r) {
  final m = r.map;
  final e = m['error'];
  if (e is Map) return str(e['message'] ?? e['status'] ?? 'HTTP ${r.status}');
  return str(m['error_description'] ?? e ?? 'HTTP ${r.status}');
}

/// 换取或刷新令牌。
Future<Map<String, dynamic>> _token(Map<String, String> cfg, Map<String, String> form) async {
  final r = await cloudRequest(
    'POST',
    _tokenUrl,
    form: {'client_id': cfg[clientIdField]!, 'client_secret': cfg[clientSecretField] ?? '', ...form},
  );
  final m = r.map;
  if (!r.ok || m['access_token'] == null) {
    // 刷新失败（如 invalid_grant）说明 refresh token 已被撤销或过期，处于测试状态的应用 7 天就会过期
    if (form['grant_type'] == 'refresh_token') throw CloudAuthExpired(_error(r));
    throw CloudException(_error(r));
  }
  return {
    'accessToken': m['access_token'],
    // 刷新时一般不会下发新的 refresh token，沿用原来的
    'refreshToken': m['refresh_token'] ?? form['refresh_token'],
    'expiresAt': expiresAtFrom(m['expires_in']),
  };
}

/// 把字符串转成 Drive 查询语法里的单引号字面量（转义反斜杠和单引号）。
String _quote(String v) => "'${v.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

/// Google 云端硬盘的 [CloudDrive] 实现。根目录 id 为 `root`。
class GoogleDrive extends CloudDrive {
  GoogleDrive(super.account, super.config);

  @override
  String get rootId => 'root';

  Map<String, String> get _auth => {'Authorization': 'Bearer ${account.auth['accessToken']}'};

  @override
  Future<void> refreshRaw() async {
    final rt = account.auth['refreshToken'];
    if (rt is! String || rt.isEmpty) throw const CloudAuthExpired();
    account.auth = {
      ...account.auth,
      ...await _token(config, {'grant_type': 'refresh_token', 'refresh_token': rt}),
    };
  }

  Future<Map<String, dynamic>> _get(String path, Map<String, String> query) async {
    final r = await cloudRequest('GET', '$_api$path', query: query, headers: _auth);
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException(_error(r));
    return r.map;
  }

  /// 拆分 `<drive_id>|<folder_id>`，返回（盘 id, 文件夹 id）；普通 id 的盘 id 为空串。
  (String, String) _split(String id) {
    final i = id.indexOf('|');
    return i < 0 ? ('', id) : (id.substring(0, i), id.substring(i + 1));
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    if (folderId == _drivesRoot) return _listDrives();
    final (driveId, parent) = _split(folderId);
    final out = <CloudFile>[
      if (folderId == rootId) ...const [
        CloudFile(id: _sharedRoot, name: '与我共享', isDir: true),
        CloudFile(id: _drivesRoot, name: '共享云端硬盘', isDir: true),
      ],
    ];
    final query = <String, String>{
      'q': folderId == _sharedRoot ? 'sharedWithMe = true and trashed = false' : '${_quote(parent)} in parents and trashed = false',
      'pageSize': '1000',
      'fields': _fileFields,
      'spaces': 'drive',
      'supportsAllDrives': 'true',
      'includeItemsFromAllDrives': 'true',
      // 「与我共享」的查询不支持这种排序
      if (folderId != _sharedRoot) 'orderBy': 'folder,name_natural',
      if (driveId.isNotEmpty) ...{'corpora': 'drive', 'driveId': driveId},
    };
    String? token;
    do {
      final m = await _get('/files', {...query, 'pageToken': ?token});
      for (final e in (m['files'] as List? ?? const [])) {
        if (e is! Map) continue;
        final file = _file(e, driveId);
        if (file != null) out.add(file);
      }
      final next = str(m['nextPageToken']);
      token = next.isEmpty || next == token ? null : next;
    } while (token != null);
    return out;
  }

  /// 把 API 条目转成 [CloudFile]：快捷方式按其目标处理；Google 文档等在线格式没有可下载内容，返回 null。
  CloudFile? _file(Map e, String driveId) {
    var id = str(e['id']);
    var mime = str(e['mimeType']);
    if (mime == _shortcutMime) {
      id = str(dig(e, ['shortcutDetails', 'targetId']));
      mime = str(dig(e, ['shortcutDetails', 'targetMimeType']));
    }
    if (id.isEmpty) return null;
    final isDir = mime == _folderMime;
    if (!isDir && mime.startsWith('application/vnd.google-apps.')) return null;
    return CloudFile(id: isDir && driveId.isNotEmpty ? '$driveId|$id' : id, name: str(e['name']), isDir: isDir, size: intOf(e['size']));
  }

  Future<List<CloudFile>> _listDrives() async {
    final out = <CloudFile>[];
    String? token;
    do {
      final m = await _get('/drives', {'pageSize': '100', 'fields': 'nextPageToken,drives(id,name)', 'pageToken': ?token});
      for (final d in (m['drives'] as List? ?? const [])) {
        if (d is! Map || str(d['id']).isEmpty) continue;
        // 共享云端硬盘的根文件夹 id 就等于盘 id
        out.add(CloudFile(id: '${d['id']}|${d['id']}', name: str(d['name']), isDir: true));
      }
      final next = str(m['nextPageToken']);
      token = next.isEmpty || next == token ? null : next;
    } while (token != null);
    return out;
  }

  /// 下载地址需要带授权头，所以有效期跟随访问令牌（未知时按 50 分钟估算）。
  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final exp = account.auth['expiresAt'];
    return CloudLink(
      '$_api/files/${Uri.encodeComponent(fileId)}?alt=media&supportsAllDrives=true',
      headers: _auth,
      expires: exp is int ? DateTime.fromMillisecondsSinceEpoch(exp) : DateTime.now().add(const Duration(minutes: 50)),
    );
  }

  /// 取可作为父目录的真实文件夹 id；两个虚拟根目录下不能新建内容。
  String _parentOf(String id) {
    if (id == _sharedRoot || id == _drivesRoot) throw const CloudUnsupported();
    return _split(id).$2;
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final r = await cloudRequest(
      'POST',
      '$_api/files',
      query: {'supportsAllDrives': 'true', 'fields': 'id'},
      headers: _auth,
      json: {
        'name': name,
        'mimeType': _folderMime,
        'parents': [_parentOf(parentId)],
      },
    );
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException(_error(r));
    final id = str(r.map['id']);
    final driveId = _split(parentId).$1;
    return driveId.isEmpty ? id : '$driveId|$id';
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final CloudResponse r;
    if (existing != null) {
      // 覆盖时只替换文件内容，保留原文件 id
      r = await cloudRequest(
        'PATCH',
        '$_upload/files/${Uri.encodeComponent(existing.id)}',
        query: {'uploadType': 'media', 'supportsAllDrives': 'true', 'fields': 'id'},
        headers: _auth,
        bytes: bytes,
        contentType: 'application/octet-stream',
      );
    } else {
      final boundary = 'muselo${Random.secure().nextInt(1 << 32).toRadixString(16)}';
      final meta = jsonEncode({
        'name': name,
        'parents': [_parentOf(parentId)],
      });
      final body = <int>[
        ...utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n'),
        ...utf8.encode('--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n'),
        ...bytes,
        ...utf8.encode('\r\n--$boundary--\r\n'),
      ];
      r = await cloudRequest(
        'POST',
        '$_upload/files',
        query: {'uploadType': 'multipart', 'supportsAllDrives': 'true', 'fields': 'id'},
        headers: _auth,
        bytes: body,
        contentType: 'multipart/related; boundary=$boundary',
      );
    }
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException(_error(r));
  }

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  /// 取文件的名称、父目录与所在共享云端硬盘（不在共享盘中时 driveId 为空）。
  Future<Map<String, dynamic>> _meta(String fileId) =>
      _get('/files/${Uri.encodeComponent(fileId)}', {'fields': 'id,name,parents,driveId', 'supportsAllDrives': 'true'});

  /// 更新文件元数据；[query] 用于 addParents / removeParents。改名、移动、放进回收站后 id 都不变。
  Future<void> _patch(String fileId, Map<String, Object> body, [Map<String, String> query = const {}]) async {
    final r = await cloudRequest(
      'PATCH',
      '$_api/files/${Uri.encodeComponent(fileId)}',
      query: {'supportsAllDrives': 'true', 'fields': 'id', ...query},
      headers: _auth,
      json: body,
    );
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException(_error(r));
  }

  /// Drive 允许同一文件夹里有同名文件，所以改名、移动前自己检查 [parent] 中是否已有名为 [name] 的其他文件。
  Future<void> _checkConflict(String parent, String name, String driveId, String fileId) async {
    final m = await _get('/files', {
      'q': '${_quote(parent)} in parents and name = ${_quote(name)} and trashed = false',
      'pageSize': '10',
      'fields': 'files(id)',
      'supportsAllDrives': 'true',
      'includeItemsFromAllDrives': 'true',
      if (driveId.isNotEmpty) ...{'corpora': 'drive', 'driveId': driveId},
    });
    final files = m['files'] as List? ?? const [];
    if (files.any((f) => f is Map && str(f['id']) != fileId)) throw CloudException('file already exists: $name');
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    final meta = await _meta(fileId);
    final driveId = str(meta['driveId']);
    // 「与我共享」里的文件可能看不到父目录，此时无法检查，直接交给接口
    for (final p in (meta['parents'] as List? ?? const [])) {
      await _checkConflict(str(p), newName, driveId, fileId);
    }
    await _patch(fileId, {'name': newName});
    return fileId;
  }

  /// 放进回收站而不是永久删除；共享云端硬盘中需要管理员或内容管理员权限。
  @override
  Future<void> deleteRaw(String fileId) => _patch(fileId, {'trashed': true});

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    final meta = await _meta(fileId);
    var target = _parentOf(folderId);
    // `root` 只是别名，parents 里是真实 id，换成真实 id 再比较
    if (target == rootId) target = str((await _get('/files/root', {'fields': 'id'}))['id']);
    final parents = [for (final p in (meta['parents'] as List? ?? const [])) str(p)];
    if (parents.contains(target)) return fileId;
    final driveId = _split(folderId).$1;
    await _checkConflict(target, str(meta['name']), driveId, fileId);
    await _patch(fileId, {}, {'addParents': target, if (parents.isNotEmpty) 'removeParents': parents.join(',')});
    return fileId;
  }
}
