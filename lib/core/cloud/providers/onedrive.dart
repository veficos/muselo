import '../drive.dart';
import '../http.dart';
import '../models.dart';

// OneDrive（Microsoft Graph）。需要在 Azure 注册的公共客户端 client id；走 PKCE，不需要 secret。
const _envClientId = String.fromEnvironment('MUSELO_ONEDRIVE_CLIENT_ID');
const _envRedirect = String.fromEnvironment('MUSELO_ONEDRIVE_REDIRECT_URI',
    defaultValue: 'https://login.microsoftonline.com/common/oauth2/nativeclient');
const _scope = 'offline_access User.Read Files.ReadWrite';
const _api = 'https://graph.microsoft.com/v1.0';
const _tokenUrl = 'https://login.microsoftonline.com/common/oauth2/v2.0/token';

/// 开发者应用参数，只来自编译时 `--dart-define`。
const _config = <String, String>{clientIdField: _envClientId, redirectUriField: _envRedirect};

/// OneDrive 的来源描述：OAuth + PKCE（每次都让用户选择账号），支持备份。
final onedriveProvider = CloudProviderInfo(
  id: 'onedrive',
  supportsBackup: true,
  config: _config,
  requiredConfig: const [clientIdField, redirectUriField],
  login: OAuthLogin(
    authorizeUrl: (cfg, state, pkce) => Uri.parse('https://login.microsoftonline.com/common/oauth2/v2.0/authorize').replace(queryParameters: {
      'client_id': cfg[clientIdField]!,
      'response_type': 'code',
      'redirect_uri': cfg[redirectUriField]!,
      'scope': _scope,
      'state': state,
      'code_challenge': pkce.challenge,
      'code_challenge_method': 'S256',
      'prompt': 'select_account',
    }),
    exchange: (cfg, code, pkce) async {
      final auth = await _token(cfg, {
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': cfg[redirectUriField]!,
        'code_verifier': pkce.verifier,
      });
      final me = await cloudRequest('GET', '$_api/me', headers: {'Authorization': 'Bearer ${auth['accessToken']}'});
      if (!me.ok) throw CloudException(_error(me));
      final m = me.map;
      return CloudLoginResult(auth, userId: str(m['id']), name: str(m['displayName'] ?? m['userPrincipalName']));
    },
  ),
  create: (a) => OneDrive(a, _config),
);

String _error(CloudResponse r) {
  final m = r.map;
  final e = m['error'];
  if (e is Map) return str(e['message'] ?? e['code']);
  return str(m['error_description'] ?? e ?? 'HTTP ${r.status}');
}

/// 换取或刷新令牌；配置里有 secret 时才发送。刷新失败抛 [CloudAuthExpired]。
Future<Map<String, dynamic>> _token(Map<String, String> cfg, Map<String, String> form) async {
  final secret = cfg[clientSecretField] ?? '';
  final r = await cloudRequest('POST', _tokenUrl, form: {
    'client_id': cfg[clientIdField]!,
    'scope': _scope,
    if (secret.isNotEmpty) 'client_secret': secret,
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

/// OneDrive 的 [CloudDrive] 实现。根目录 id 为 `root`，上传按路径 PUT，同名文件直接覆盖。
class OneDrive extends CloudDrive {
  OneDrive(super.account, super.config);

  @override
  String get rootId => 'root';

  Map<String, String> get _headers => {'Authorization': 'Bearer ${account.auth['accessToken']}'};

  /// 发送 Graph 请求；[url] 可以是相对路径或分页返回的完整 nextLink。
  Future<CloudResponse> _req(String method, String url, {Object? json, List<int>? bytes, String? contentType}) async {
    final r = await cloudRequest(method, url.startsWith('http') ? url : '$_api$url',
        headers: _headers, json: json, bytes: bytes, contentType: contentType);
    if (r.status == 401) throw const CloudAuthExpired();
    return r;
  }

  @override
  Future<void> refreshRaw() async {
    final rt = account.auth['refreshToken'];
    if (rt is! String || rt.isEmpty) throw const CloudAuthExpired();
    account.auth = await _token(config, {'grant_type': 'refresh_token', 'refresh_token': rt});
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    String? next = '/me/drive/items/${Uri.encodeComponent(folderId)}/children?\$top=999'
        '&\$select=id,name,size,folder,file,lastModifiedDateTime';
    while (next != null) {
      final r = await _req('GET', next);
      if (!r.ok) throw CloudException(_error(r));
      final m = r.map;
      for (final item in (m['value'] as List? ?? const [])) {
        if (item is! Map) continue;
        out.add(CloudFile(
          id: str(item['id']),
          name: str(item['name']),
          isDir: item['folder'] != null,
          size: intOf(item['size']),
        ));
      }
      next = m['@odata.nextLink'] as String?;
    }
    return out;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    // 这里故意不加 $select：个人账号下用了 $select 有时会丢失下载地址注解
    final r = await _req('GET', '/me/drive/items/${Uri.encodeComponent(fileId)}');
    if (!r.ok) throw CloudException(_error(r));
    final url = r.map['@microsoft.graph.downloadUrl'] ?? r.map['@content.downloadUrl'];
    if (url is! String || url.isEmpty) throw const CloudException('no download url');
    return CloudLink(url, expires: DateTime.now().add(const Duration(minutes: 50)));
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final r = await _req('POST', '/me/drive/items/${Uri.encodeComponent(parentId)}/children',
        json: {'name': name, 'folder': {}, '@microsoft.graph.conflictBehavior': 'fail'});
    if (!r.ok) throw CloudException(_error(r));
    return str(r.map['id']);
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final r = await _req('PUT', '/me/drive/items/${Uri.encodeComponent(parentId)}:/${Uri.encodeComponent(name)}:/content',
        bytes: bytes, contentType: 'application/octet-stream');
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

  /// 改名或移动都是 PATCH 同一个条目；conflictBehavior=fail 让同名冲突返回 409 而不是覆盖或自动改名。
  Future<String> _patch(String fileId, Map<String, Object> body) async {
    final r = await _req('PATCH', '/me/drive/items/${Uri.encodeComponent(fileId)}?@microsoft.graph.conflictBehavior=fail', json: body);
    if (r.status == 409) throw CloudException('file already exists: ${_error(r)}');
    if (!r.ok) throw CloudException(_error(r));
    final id = str(r.map['id']);
    return id.isEmpty ? fileId : id;
  }

  @override
  Future<String> renameRaw(String fileId, String newName) => _patch(fileId, {'name': newName});

  /// 删除后进入 OneDrive 回收站。
  @override
  Future<void> deleteRaw(String fileId) async {
    final r = await _req('DELETE', '/me/drive/items/${Uri.encodeComponent(fileId)}');
    if (!r.ok) throw CloudException(_error(r));
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    // `root` 只是别名，parentReference 里是真实 id，所以目标文件夹也换成真实 id 再比较
    Future<Map<String, dynamic>> item(String id) async {
      final r = await _req('GET', '/me/drive/items/${Uri.encodeComponent(id)}?\$select=id,parentReference');
      if (!r.ok) throw CloudException(_error(r));
      return r.map;
    }
    final target = str((await item(folderId))['id']);
    if (str(dig(await item(fileId), ['parentReference', 'id'])) == target) return fileId;
    return _patch(fileId, {'parentReference': {'id': target}});
  }
}
