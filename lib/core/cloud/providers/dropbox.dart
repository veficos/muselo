import 'dart:convert';

import '../drive.dart';
import '../http.dart';
import '../models.dart';

// Dropbox（API v2）。需要在 Dropbox App Console 创建应用并提供 App key；App secret 可选，不提供时走 PKCE。
// 文件 id 直接用小写路径（根目录为空串），这样建文件夹和上传都能按路径拼接。
const _envClientId = String.fromEnvironment('MUSELO_DROPBOX_CLIENT_ID');
const _envClientSecret = String.fromEnvironment('MUSELO_DROPBOX_CLIENT_SECRET');
const _envRedirect = String.fromEnvironment('MUSELO_DROPBOX_REDIRECT_URI', defaultValue: 'http://localhost');
const _api = 'https://api.dropboxapi.com/2';

/// 开发者应用参数，只来自编译时 `--dart-define`。
const _config = <String, String>{clientIdField: _envClientId, clientSecretField: _envClientSecret, redirectUriField: _envRedirect};

/// Dropbox 的来源描述：OAuth 登录（`token_access_type=offline` 以获得 refresh token），支持备份。
final dropboxProvider = CloudProviderInfo(
  id: 'dropbox',
  supportsBackup: true,
  config: _config,
  requiredConfig: const [clientIdField, redirectUriField],
  login: OAuthLogin(
    authorizeUrl: (cfg, state, pkce) => Uri.parse('https://www.dropbox.com/oauth2/authorize').replace(queryParameters: {
      'client_id': cfg[clientIdField]!,
      'response_type': 'code',
      'redirect_uri': cfg[redirectUriField]!,
      'token_access_type': 'offline',
      'state': state,
      if ((cfg[clientSecretField] ?? '').isEmpty) ...{'code_challenge': pkce.challenge, 'code_challenge_method': 'S256'},
    }),
    exchange: (cfg, code, pkce) async {
      final auth = await _token(cfg, {
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': cfg[redirectUriField]!,
        if ((cfg[clientSecretField] ?? '').isEmpty) 'code_verifier': pkce.verifier,
      });
      final r = await cloudRequest('POST', '$_api/users/get_current_account',
          headers: {'Authorization': 'Bearer ${auth['accessToken']}'});
      if (!r.ok) throw CloudException(_error(r));
      final m = r.map;
      return CloudLoginResult(auth, userId: str(m['account_id']), name: str(dig(m, ['name', 'display_name']) ?? m['email']));
    },
  ),
  create: (a) => Dropbox(a, _config),
);

String _error(CloudResponse r) {
  final m = r.map;
  return str(m['error_summary'] ?? m['error_description'] ?? (r.text.isNotEmpty && r.text.length < 200 ? r.text : 'HTTP ${r.status}'));
}

/// 换取或刷新令牌；没有 secret 时不发送 client_secret。刷新失败抛 [CloudAuthExpired]。
Future<Map<String, dynamic>> _token(Map<String, String> cfg, Map<String, String> form) async {
  final secret = cfg[clientSecretField] ?? '';
  final r = await cloudRequest('POST', 'https://api.dropboxapi.com/oauth2/token', form: {
    'client_id': cfg[clientIdField]!,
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
    'expiresAt': expiresAtFrom(m['expires_in'], fallbackSeconds: 14400),
  };
}

/// Dropbox 的 [CloudDrive] 实现，上传使用 overwrite 模式直接覆盖同名文件。
class Dropbox extends CloudDrive {
  Dropbox(super.account, super.config);

  @override
  String get rootId => '';

  Future<CloudResponse> _rpc(String path, Object body) async {
    final r = await cloudRequest('POST', '$_api$path', headers: {'Authorization': 'Bearer ${account.auth['accessToken']}'}, json: body);
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException(_error(r));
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
    var m = (await _rpc('/files/list_folder', {'path': folderId, 'limit': 2000})).map;
    while (true) {
      for (final e in (m['entries'] as List? ?? const [])) {
        if (e is! Map) continue;
        final tag = e['.tag'];
        if (tag != 'file' && tag != 'folder') continue;
        out.add(CloudFile(
          id: str(e['path_lower']),
          name: str(e['name']),
          isDir: tag == 'folder',
          size: intOf(e['size']),
        ));
      }
      if (m['has_more'] != true) break;
      m = (await _rpc('/files/list_folder/continue', {'cursor': m['cursor']})).map;
    }
    return out;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final m = (await _rpc('/files/get_temporary_link', {'path': fileId})).map;
    final link = m['link'];
    if (link is! String) throw const CloudException('no link');
    return CloudLink(link, expires: DateTime.now().add(const Duration(hours: 3)));
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final m = (await _rpc('/files/create_folder_v2', {'path': '$parentId/$name', 'autorename': false})).map;
    return str(dig(m, ['metadata', 'path_lower']));
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final r = await cloudRequest('POST', 'https://content.dropboxapi.com/2/files/upload',
        headers: {
          'Authorization': 'Bearer ${account.auth['accessToken']}',
          // Dropbox-API-Arg 请求头只接受 ASCII，中文等字符必须转成 \uXXXX 转义
          'Dropbox-API-Arg': _asciiJson({'path': '$parentId/$name', 'mode': 'overwrite', 'mute': true}),
        },
        bytes: bytes,
        contentType: 'application/octet-stream');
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

  /// 小写路径的父目录部分（根目录为空串）。
  static String _parent(String path) {
    final i = path.lastIndexOf('/');
    return i <= 0 ? '' : path.substring(0, i);
  }

  /// 改名和移动都用 move_v2；autorename=false 时目标已存在会返回 409（to/conflict），不会覆盖。
  Future<String> _move(String from, String to) async {
    final m = (await _rpc('/files/move_v2', {'from_path': from, 'to_path': to, 'autorename': false})).map;
    final id = str(dig(m, ['metadata', 'path_lower']));
    return id.isEmpty ? to.toLowerCase() : id;
  }

  @override
  Future<String> renameRaw(String fileId, String newName) => _move(fileId, '${_parent(fileId)}/$newName');

  /// 删除的文件可在 Dropbox 网页的「已删除文件」中恢复。
  @override
  Future<void> deleteRaw(String fileId) async {
    await _rpc('/files/delete_v2', {'path': fileId});
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    if (_parent(fileId) == folderId.toLowerCase()) return fileId;
    // id 是小写路径，要先取原始大小写的文件名，否则移动后文件名会变成小写
    final name = str((await _rpc('/files/get_metadata', {'path': fileId})).map['name']);
    if (name.isEmpty) throw const CloudException('no file name');
    return _move(fileId, '$folderId/$name');
  }
}

String _asciiJson(Object value) => jsonEncode(value).replaceAllMapped(
    RegExp(r'[^\x00-\x7F]'), (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}');
