import 'dart:convert';

import '../drive.dart';
import '../http.dart';
import '../models.dart';

// Box 网盘（API 2.0）。需要在 Box 开发者控制台创建 OAuth 2.0 应用，提供 client id 与 client secret。
const _envClientId = String.fromEnvironment('MUSELO_BOX_CLIENT_ID');
const _envClientSecret = String.fromEnvironment('MUSELO_BOX_CLIENT_SECRET');
const _envRedirect = String.fromEnvironment('MUSELO_BOX_REDIRECT_URI', defaultValue: 'http://localhost');
const _api = 'https://api.box.com/2.0';

/// 开发者应用参数，只来自编译时 `--dart-define`，不提供应用内配置。
const _config = <String, String>{clientIdField: _envClientId, clientSecretField: _envClientSecret, redirectUriField: _envRedirect};

/// Box 的来源描述：OAuth 授权码登录，支持备份。
final boxProvider = CloudProviderInfo(
  id: 'box',
  supportsBackup: true,
  config: _config,
  requiredConfig: const [clientIdField, clientSecretField, redirectUriField],
  login: OAuthLogin(
    authorizeUrl: (cfg, state, pkce) => Uri.parse('https://account.box.com/api/oauth2/authorize').replace(queryParameters: {
      'client_id': cfg[clientIdField]!,
      'response_type': 'code',
      'redirect_uri': cfg[redirectUriField]!,
      'state': state,
    }),
    exchange: (cfg, code, pkce) async {
      final auth = await _token(cfg, {'grant_type': 'authorization_code', 'code': code, 'redirect_uri': cfg[redirectUriField]!});
      final r = await cloudRequest('GET', '$_api/users/me', headers: {'Authorization': 'Bearer ${auth['accessToken']}'});
      if (!r.ok) throw CloudException(_error(r));
      final m = r.map;
      return CloudLoginResult(auth, userId: str(m['id']), name: str(m['name'] ?? m['login']));
    },
  ),
  create: (a) => BoxDrive(a, _config),
);

String _error(CloudResponse r) {
  final m = r.map;
  return str(m['message'] ?? m['error_description'] ?? m['error'] ?? 'HTTP ${r.status}');
}

/// 用授权码或 refresh token 换取令牌。刷新失败抛 [CloudAuthExpired]，促使用户重新登录。
Future<Map<String, dynamic>> _token(Map<String, String> cfg, Map<String, String> form) async {
  final r = await cloudRequest('POST', 'https://api.box.com/oauth2/token', form: {
    'client_id': cfg[clientIdField]!,
    'client_secret': cfg[clientSecretField] ?? '',
    ...form,
  });
  final m = r.map;
  if (!r.ok || m['access_token'] == null) {
    if (form['grant_type'] == 'refresh_token') throw CloudAuthExpired(_error(r));
    throw CloudException(_error(r));
  }
  return {
    'accessToken': m['access_token'],
    'refreshToken': m['refresh_token'] ?? form['refresh_token'],
    'expiresAt': expiresAtFrom(m['expires_in']),
  };
}

/// Box 的 [CloudDrive] 实现。根目录 id 为 `0`，上传同名文件时走新版本接口覆盖。
class BoxDrive extends CloudDrive {
  BoxDrive(super.account, super.config);

  @override
  String get rootId => '0';

  Map<String, String> get _auth => {'Authorization': 'Bearer ${account.auth['accessToken']}'};

  @override
  Future<void> refreshRaw() async {
    final rt = account.auth['refreshToken'];
    if (rt is! String || rt.isEmpty) throw const CloudAuthExpired();
    account.auth = await _token(config, {'grant_type': 'refresh_token', 'refresh_token': rt});
  }

  CloudResponse _check(CloudResponse r) {
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException(_error(r));
    return r;
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    var offset = 0;
    while (true) {
      final m = _check(await cloudRequest('GET', '$_api/folders/$folderId/items', headers: _auth, query: {
        'limit': '1000',
        'offset': '$offset',
        'fields': 'id,type,name,size,modified_at',
      })).map;
      final entries = m['entries'] as List? ?? const [];
      for (final e in entries) {
        if (e is! Map || (e['type'] != 'file' && e['type'] != 'folder')) continue;
        out.add(CloudFile(
          id: str(e['id']),
          name: str(e['name']),
          isDir: e['type'] == 'folder',
          size: intOf(e['size']),
        ));
      }
      offset += entries.length;
      if (entries.isEmpty || offset >= intOf(m['total_count'])) break;
    }
    return out;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    // 接口返回 302，Location 是不需要授权头的临时下载地址，所以不能跟随重定向
    var r = await cloudRequest('GET', '$_api/files/$fileId/content', headers: _auth, followRedirects: false);
    // 202 表示文件尚未就绪：按 Retry-After（限制在 1~10 秒）等待后重试，最多 3 次
    for (var i = 0; i < 3 && r.status == 202; i++) {
      final wait = int.tryParse(r.headers.value('retry-after') ?? '') ?? 2;
      await Future<void>.delayed(Duration(seconds: wait.clamp(1, 10)));
      r = await cloudRequest('GET', '$_api/files/$fileId/content', headers: _auth, followRedirects: false);
    }
    if (r.status == 401) throw const CloudAuthExpired();
    final location = r.headers.value('location');
    if (location == null) throw CloudException(_error(r));
    return CloudLink(location, expires: DateTime.now().add(const Duration(minutes: 10)));
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final r = await cloudRequest('POST', '$_api/folders', headers: _auth, json: {'name': name, 'parent': {'id': parentId}});
    // 409：同名文件夹已存在，直接复用冲突信息里的 id
    if (r.status == 409) {
      final conflicts = dig(r.map, ['context_info', 'conflicts']);
      final id = conflicts is List && conflicts.isNotEmpty ? dig(conflicts[0], ['id']) : null;
      if (id != null) return str(id);
    }
    return str(_check(r).map['id']);
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final part = buildMultipart(
      existing == null ? {'attributes': jsonEncode({'name': name, 'parent': {'id': parentId}})} : {},
      {'file': (name, bytes)},
    );
    final url = existing == null
        ? 'https://upload.box.com/api/2.0/files/content'
        : 'https://upload.box.com/api/2.0/files/${existing.id}/content';
    _check(await cloudRequest('POST', url, headers: _auth, bytes: part.body, contentType: part.contentType));
  }

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  /// 更新文件信息；同名冲突时 Box 返回 409（item_name_in_use），不会覆盖。改名和移动后 id 不变。
  Future<String> _update(String fileId, Map<String, Object> body, {String kind = 'files'}) async {
    final r = await cloudRequest('PUT', '$_api/$kind/$fileId', headers: _auth, query: {'fields': 'id'}, json: body);
    if (r.status == 409) throw CloudException('file already exists: ${_error(r)}');
    final id = str(_check(r).map['id']);
    return id.isEmpty ? fileId : id;
  }

  @override
  Future<String> renameRaw(String fileId, String newName) => _update(fileId, {'name': newName});

  // 文件夹走 /folders 接口；删除时 recursive=true 连同内容一起删（进回收站）。
  @override
  Future<String> renameFolderRaw(String folderId, String newName) => _update(folderId, {'name': newName}, kind: 'folders');

  @override
  Future<void> deleteFolderRaw(String folderId) async {
    _check(await cloudRequest('DELETE', '$_api/folders/$folderId', headers: _auth, query: {'recursive': 'true'}));
  }

  @override
  Future<String> moveFolderRaw(String folderId, String parentId) async {
    final m = _check(await cloudRequest('GET', '$_api/folders/$folderId', headers: _auth, query: {'fields': 'parent'})).map;
    if (str(dig(m, ['parent', 'id'])) == parentId) return folderId;
    return _update(folderId, {'parent': {'id': parentId}}, kind: 'folders');
  }

  /// 删除后进入 Box 回收站。
  @override
  Future<void> deleteRaw(String fileId) async {
    _check(await cloudRequest('DELETE', '$_api/files/$fileId', headers: _auth));
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    final m = _check(await cloudRequest('GET', '$_api/files/$fileId', headers: _auth, query: {'fields': 'parent'})).map;
    if (str(dig(m, ['parent', 'id'])) == folderId) return fileId;
    return _update(fileId, {'parent': {'id': folderId}});
  }
}
