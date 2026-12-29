import 'dart:async';

import 'package:crypto/crypto.dart';

import '../drive.dart';
import '../http.dart';
import '../models.dart';

// 123 云盘（开放平台）。需要开放平台应用的 client id、client secret 以及已注册的回调地址。
const _envClientId = String.fromEnvironment('MUSELO_123_CLIENT_ID');
const _envClientSecret = String.fromEnvironment('MUSELO_123_CLIENT_SECRET');
const _envRedirect = String.fromEnvironment('MUSELO_123_REDIRECT_URI', defaultValue: 'http://localhost');
const _api = 'https://open-api.123pan.com';

/// 开发者应用参数，只来自编译时 `--dart-define`。
const _config = <String, String>{clientIdField: _envClientId, clientSecretField: _envClientSecret, redirectUriField: _envRedirect};

/// 123 云盘的来源描述：OAuth 授权码登录，支持备份。
final cloud123Provider = CloudProviderInfo(
  id: 'cloud123',
  supportsBackup: true,
  config: _config,
  requiredConfig: const [clientIdField, clientSecretField, redirectUriField],
  login: OAuthLogin(
    authorizeUrl: (cfg, state, pkce) => Uri.parse('https://www.123pan.com/auth').replace(queryParameters: {
      'client_id': cfg[clientIdField]!,
      'redirect_uri': cfg[redirectUriField]!,
      'response_type': 'code',
      'scope': 'user:base,file:all:read,file:all:write',
      'state': state,
    }),
    exchange: (cfg, code, pkce) async {
      final auth = await _token(cfg, {'grant_type': 'authorization_code', 'code': code, 'redirect_uri': cfg[redirectUriField]!});
      final r = await cloudRequest('GET', '$_api/api/v1/user/info', headers: _headers(auth['accessToken'] as String));
      final m = r.map;
      if (intOf(m['code']) != 0) throw CloudException(str(m['message']));
      final d = m['data'];
      return CloudLoginResult(auth, userId: str(dig(d, ['uid']) ?? dig(d, ['userId'])), name: str(dig(d, ['nickname'])));
    },
  ),
  create: (a) => Cloud123(a, _config),
);

/// 开放平台接口要求同时携带 Bearer 令牌和 `Platform: open_platform`。
Map<String, String> _headers(String token) => {'Authorization': 'Bearer $token', 'Platform': 'open_platform'};

/// 换取或刷新令牌。令牌字段可能在顶层也可能在 `data` 里；刷新失败抛 [CloudAuthExpired]。
Future<Map<String, dynamic>> _token(Map<String, String> cfg, Map<String, String> form) async {
  final r = await cloudRequest('POST', '$_api/api/v1/oauth2/access_token', form: {
    'client_id': cfg[clientIdField]!,
    'client_secret': cfg[clientSecretField] ?? '',
    ...form,
  });
  final m = r.map;
  final d = m['access_token'] != null ? m : (m['data'] is Map ? m['data'] as Map : const {});
  if (d['access_token'] == null) {
    final msg = str(m['message'] ?? m['error_description'] ?? 'HTTP ${r.status}');
    if (form['grant_type'] == 'refresh_token') throw CloudAuthExpired(msg);
    throw CloudException(msg);
  }
  return {
    'accessToken': d['access_token'],
    'refreshToken': d['refresh_token'] ?? form['refresh_token'],
    'expiresAt': expiresAtFrom(d['expires_in'], fallbackSeconds: 7200),
  };
}

/// 123 云盘的 [CloudDrive] 实现。
class Cloud123 extends CloudDrive {
  Cloud123(super.account, super.config);

  @override
  String get rootId => '0';

  Map<String, String> get _h => _headers(account.auth['accessToken'] as String? ?? '');

  @override
  Future<void> refreshRaw() async {
    final rt = account.auth['refreshToken'];
    if (rt is! String || rt.isEmpty) throw const CloudAuthExpired();
    account.auth = await _token(config, {'grant_type': 'refresh_token', 'refresh_token': rt});
  }

  dynamic _data(CloudResponse r) {
    final m = r.map;
    final code = intOf(m['code']);
    if (r.status == 401 || code == 401) throw const CloudAuthExpired();
    if (code != 0 || m.isEmpty) throw CloudException(str(m['message'] ?? 'HTTP ${r.status}'));
    return m['data'];
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    String? last;
    final seen = <String>{};
    while (true) {
      final d = _data(await cloudRequest('GET', '$_api/api/v2/file/list', headers: _h, query: {
        'parentFileId': folderId,
        'limit': '100',
        'trashed': '0',
        'lastFileId': ?last,
      }));
      final list = dig(d, ['fileList']) as List? ?? const [];
      for (final e in list) {
        if (e is! Map || intOf(e['trashed']) == 1) continue;
        // 翻页时出现重复文件说明游标异常，跳过已见过的项
        if (!seen.add(str(e['fileId']))) continue;
        out.add(CloudFile(
          id: str(e['fileId']),
          name: str(e['filename']),
          isDir: intOf(e['type']) == 1,
          size: intOf(e['size']),
        ));
      }
      final next = str(dig(d, ['lastFileId']));
      // -1 表示最后一页；游标没变，或空页却仍给游标，说明服务端在原地打转，停止以免死循环
      if (next.isEmpty || next == '-1' || next == last || list.isEmpty) break;
      last = next;
    }
    return out;
  }

  /// 优先取原文件下载地址；取不到时（例如下载流量不足，code 5113）退回转码后的播放地址。
  /// 登录失效直接抛出，不走回退。
  @override
  Future<CloudLink> linkRaw(String fileId) async {
    Object error;
    try {
      final d = _data(await cloudRequest('GET', '$_api/api/v1/file/download_info', headers: _h, query: {'fileId': fileId}));
      final url = _firstUrl(d, const ['downloadUrl', 'download_url', 'url']);
      if (url.isNotEmpty) return CloudLink(url, expires: DateTime.now().add(const Duration(minutes: 20)));
      error = const CloudException('no download url');
    } on CloudAuthExpired {
      rethrow;
    } on CloudException catch (e) {
      error = e;
    }
    final transcoded = await _transcodeUrl(fileId).catchError((Object _) => '', test: (e) => e is! CloudAuthExpired);
    if (transcoded.isNotEmpty) return CloudLink(transcoded, expires: DateTime.now().add(const Duration(minutes: 20)));
    throw error;
  }

  static String _firstUrl(dynamic d, List<String> keys) {
    for (final k in keys) {
      final v = d is Map ? d[k] : null;
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return '';
  }

  /// 转码列表中已完成（status 255）且清晰度最高的地址，没有则返回空串。
  Future<String> _transcodeUrl(String fileId) async {
    final d = _data(await cloudRequest('GET', '$_api/api/v1/video/transcode/list', headers: _h, query: {'fileId': fileId}));
    final rows = <(int, String)>[];
    for (final e in (dig(d, ['list']) as List? ?? const [])) {
      if (e is! Map || e['url'] is! String || str(e['url']).trim().isEmpty) continue;
      if (e['status'] != null && intOf(e['status']) != 255) continue;
      final height = e['height'] is num ? (e['height'] as num).toInt() : int.tryParse(str(e['resolution']).replaceAll(RegExp(r'\D'), '')) ?? 0;
      rows.add((height, str(e['url']).trim()));
    }
    rows.sort((a, b) => b.$1 - a.$1);
    return rows.isEmpty ? '' : rows.first.$2;
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final d = _data(await cloudRequest('POST', '$_api/upload/v1/file/mkdir', headers: _h, json: {'parentID': parentId, 'name': name}));
    return str(dig(d, ['dirID']) ?? dig(d, ['fileID']));
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final d = _data(await cloudRequest('POST', '$_api/upload/v2/file/create', headers: _h, json: {
      'parentFileID': int.tryParse(parentId) ?? 0,
      'filename': name,
      'etag': md5.convert(bytes).toString(),
      'size': bytes.length,
      'duplicate': 2,
      'containDir': false,
    }));
    // reuse：服务端已有相同 MD5 的文件，秒传完成
    if (dig(d, ['reuse']) == true) return;
    final preuploadId = str(dig(d, ['preuploadID']));
    final sliceSize = intOf(dig(d, ['sliceSize']));
    final servers = dig(d, ['servers']);
    var server = servers is List && servers.isNotEmpty ? str(servers.first) : '';
    if (server.isEmpty) throw const CloudException('no upload server');
    if (!server.startsWith('http')) server = 'https://$server';
    final step = sliceSize > 0 ? sliceSize : bytes.length;
    for (var i = 0, no = 1; i < bytes.length; i += step, no++) {
      final slice = bytes.sublist(i, i + step > bytes.length ? bytes.length : i + step);
      final part = buildMultipart(
        {'preuploadID': preuploadId, 'sliceNo': '$no', 'sliceMD5': md5.convert(slice).toString()},
        {'slice': (name, slice)},
      );
      _data(await cloudRequest('POST', '$server/upload/v2/file/slice', headers: _h, bytes: part.body, contentType: part.contentType));
    }
    // 分片传完后轮询合并结果，每秒一次，最多 30 次
    for (var i = 0; i < 30; i++) {
      final r = await cloudRequest('POST', '$_api/upload/v2/file/upload_complete', headers: _h, json: {'preuploadID': preuploadId});
      final m = r.map;
      if (r.status == 401) throw const CloudAuthExpired();
      final code = intOf(m['code']);
      // 20101/20103 表示服务端仍在校验合并；返回完成但 fileID 为 0 时也继续等待
      if (code == 0 && dig(m, ['data', 'completed']) == true && intOf(dig(m, ['data', 'fileID'])) != 0) return;
      if (code != 0 && code != 20101 && code != 20103) throw CloudException(str(m['message'] ?? 'HTTP ${r.status}'));
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    throw const CloudException('upload not completed');
  }

  // ---- 文件管理。改名、移动前先列出目标文件夹检查重名；删除进回收站。接口要求数字 id。

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  static int _num(String id) => int.tryParse(id) ?? (throw CloudException('bad file id $id'));

  /// 查询文件名与所在文件夹 id。
  Future<(String, String)> _info(String fileId) async {
    final d = _data(await cloudRequest('GET', '$_api/api/v1/file/detail', headers: _h, query: {'fileID': fileId}));
    return (str(dig(d, ['filename'])), str(dig(d, ['parentFileID'])));
  }

  /// 列出文件夹 [folderId]，返回（[fileId] 是否在其中, 除它外是否已有名为 [name] 的项）。
  Future<(bool, bool)> _scan(String folderId, String name, String fileId) async {
    var inside = false, taken = false;
    for (final f in await listRaw(folderId)) {
      if (f.id == fileId) {
        inside = true;
      } else if (name.isNotEmpty && f.name == name) {
        taken = true;
      }
    }
    return (inside, taken);
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    final (_, parent) = await _info(fileId);
    if (parent.isNotEmpty) {
      final (inside, taken) = await _scan(parent, newName, fileId);
      if (inside && taken) throw CloudException('$newName already exists');
    }
    _data(await cloudRequest('PUT', '$_api/api/v1/file/name', headers: _h, json: {'fileId': _num(fileId), 'fileName': newName}));
    return fileId;
  }

  @override
  Future<void> deleteRaw(String fileId) async {
    _data(await cloudRequest('POST', '$_api/api/v1/file/trash', headers: _h, json: {
      'fileIDs': [_num(fileId)],
    }));
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    final (name, _) = await _info(fileId);
    final (inside, taken) = await _scan(folderId, name, fileId);
    if (inside) return fileId;
    if (taken) throw CloudException('$name already exists');
    _data(await cloudRequest('POST', '$_api/api/v1/file/move', headers: _h, json: {
      'fileIDs': [_num(fileId)],
      'toParentFileID': _num(folderId),
    }));
    return fileId;
  }
}
