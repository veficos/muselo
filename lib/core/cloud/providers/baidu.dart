import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../drive.dart';
import '../http.dart';
import '../models.dart';

// 百度网盘（xpan 开放平台）。需要百度网盘开放平台应用的 AppKey 与 SecretKey，以及注册的回调地址，
// 三者都只能通过编译时 --dart-define 提供。文件夹 id 是完整路径（根目录为 /），文件 id 是 fs_id。

const _envClientId = String.fromEnvironment('MUSELO_BAIDU_APP_KEY');
const _envClientSecret = String.fromEnvironment('MUSELO_BAIDU_SECRET_KEY');
const _envRedirect = String.fromEnvironment('MUSELO_BAIDU_REDIRECT_URI', defaultValue: 'http://localhost');
/// 百度接口要求的 User-Agent，下载时也必须携带。
const _ua = 'pan.baidu.com';
const _api = 'https://pan.baidu.com/rest/2.0/xpan';

/// 开发者应用参数，只来自编译时 --dart-define；缺任一项时该网盘不可登录。
const _config = <String, String>{clientIdField: _envClientId, clientSecretField: _envClientSecret, redirectUriField: _envRedirect};

/// 百度网盘的描述：OAuth 授权码登录，支持歌单备份。
final baiduProvider = CloudProviderInfo(
  id: 'baidu',
  supportsBackup: true,
  config: _config,
  requiredConfig: const [clientIdField, clientSecretField, redirectUriField],
  login: OAuthLogin(
    authorizeUrl: (cfg, state, pkce) => Uri.parse('https://openapi.baidu.com/oauth/2.0/authorize').replace(queryParameters: {
      'response_type': 'code',
      'client_id': cfg[clientIdField]!,
      'redirect_uri': cfg[redirectUriField]!,
      'scope': 'basic,netdisk',
      'display': 'mobile',
      // 每次都要求重新登录（支持百度网盘 App 扫码），方便切换账号。
      'force_login': '1',
      'qrcode': '1',
      'state': state,
    }),
    exchange: (cfg, code, pkce) async {
      final auth = await _token(cfg, {'grant_type': 'authorization_code', 'code': code, 'redirect_uri': cfg[redirectUriField]!});
      final r = await cloudRequest('GET', '$_api/nas',
          query: {'method': 'uinfo', 'access_token': auth['accessToken'] as String}, headers: {'User-Agent': _ua});
      final m = r.map;
      if (intOf(m['errno']) != 0) throw CloudException(_error(m));
      return CloudLoginResult(auth, userId: str(m['uk']), name: str(m['netdisk_name'] ?? m['baidu_name']));
    },
  ),
  create: (a) => BaiduDrive(a, _config),
);

/// 从百度的错误响应中取出可读的错误信息。
String _error(Map<String, dynamic> m) =>
    str(m['error_description'] ?? m['errmsg'] ?? m['show_msg'] ?? (m['errno'] != null ? 'errno ${m['errno']}' : 'error'));

/// 请求 OAuth 令牌（授权码换取或刷新）。刷新失败抛 [CloudAuthExpired]；缺少有效期时按 30 天计。
Future<Map<String, dynamic>> _token(Map<String, String> cfg, Map<String, String> query) async {
  final r = await cloudRequest('GET', 'https://openapi.baidu.com/oauth/2.0/token', headers: {'User-Agent': _ua}, query: {
    'client_id': cfg[clientIdField]!,
    'client_secret': cfg[clientSecretField] ?? '',
    ...query,
  });
  final m = r.map;
  if (m['access_token'] == null) {
    if (query['grant_type'] == 'refresh_token') throw CloudAuthExpired(_error(m));
    throw CloudException(_error(m));
  }
  return {
    'accessToken': m['access_token'],
    'refreshToken': m['refresh_token'] ?? query['refresh_token'],
    'expiresAt': expiresAtFrom(m['expires_in'], fallbackSeconds: 2592000),
  };
}

/// 百度网盘的网盘操作，访问令牌以 access_token 查询参数传递。
class BaiduDrive extends CloudDrive {
  BaiduDrive(super.account, super.config);

  @override
  String get rootId => '/';

  String get _token2 => account.auth['accessToken'] as String? ?? '';

  @override
  Future<void> refreshRaw() async {
    final rt = account.auth['refreshToken'];
    if (rt is! String || rt.isEmpty) throw const CloudAuthExpired();
    account.auth = await _token(config, {'grant_type': 'refresh_token', 'refresh_token': rt});
  }

  /// 检查 errno：401 及 errno 110 / 111 / -6 视为令牌失效，其他非 0 值为业务错误。
  Map<String, dynamic> _check(CloudResponse r) {
    final m = r.map;
    final errno = intOf(m['errno']);
    if (r.status == 401 || errno == 110 || errno == 111 || errno == -6) throw const CloudAuthExpired();
    if (errno != 0 || (!r.ok && m.isEmpty)) throw CloudException(_error(m));
    return m;
  }

  Future<Map<String, dynamic>> _get(String path, Map<String, String> query) async =>
      _check(await cloudRequest('GET', '$_api$path', headers: {'User-Agent': _ua}, query: {...query, 'access_token': _token2}));

  Future<Map<String, dynamic>> _post(String url, Map<String, String> query, Map<String, String> form) async =>
      _check(await cloudRequest('POST', url, headers: {'User-Agent': _ua}, query: {...query, 'access_token': _token2}, form: form));

  // 每页 1000 项，按 has_more 翻页。
  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    var start = 0;
    while (true) {
      final m = await _get('/file', {
        'method': 'list',
        'dir': folderId,
        'order': 'name',
        'start': '$start',
        'limit': '1000',
        'web': '1',
        'folder': '0',
      });
      final list = m['list'] as List? ?? const [];
      for (final e in list) {
        if (e is! Map) continue;
        final isDir = intOf(e['isdir']) == 1;
        out.add(CloudFile(
          id: isDir ? str(e['path']) : str(e['fs_id']),
          name: str(e['server_filename']),
          isDir: isDir,
          size: intOf(e['size']),
        ));
      }
      if (intOf(m['has_more']) != 1 || list.isEmpty) break;
      start += list.length;
    }
    return out;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final m = await cloudRequest('GET', 'https://pan.baidu.com/rest/2.0/xpan/multimedia', headers: {'User-Agent': _ua}, query: {
      'method': 'filemetas',
      'fsids': '[$fileId]',
      'dlink': '1',
      'access_token': _token2,
    });
    final list = _check(m)['list'];
    final meta = list is List ? list.firstWhere((e) => e is Map && str(e['fs_id']) == fileId, orElse: () => null) : null;
    if (meta == null) throw const CloudException('file not found');
    final dlink = dig(meta, ['dlink']);
    if (dlink is! String || dlink.isEmpty) throw const CloudException('no dlink');
    final uri = Uri.parse(dlink);
    final url = uri.replace(queryParameters: {...uri.queryParameters, 'access_token': _token2}).toString();
    // dlink 会 302 到 *.baidupcs.com，跟随跳转时也必须带同样的 User-Agent。
    return CloudLink(url, headers: const {'User-Agent': _ua, 'Referer': 'https://pan.baidu.com/'}, expires: DateTime.now().add(const Duration(hours: 7)));
  }

  String _join(String dir, String name) => dir.endsWith('/') ? '$dir$name' : '$dir/$name';

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final path = _join(parentId, name);
    final r = await cloudRequest('POST', '$_api/file',
        headers: {'User-Agent': _ua},
        query: {'method': 'create', 'access_token': _token2},
        form: {'path': path, 'isdir': '1', 'rtype': '0'});
    // errno -8 表示文件夹已存在，视为成功。
    if (intOf(r.map['errno']) != -8) _check(r);
    return path;
  }

  // 百度三步上传：precreate（按 4MB 分块提交 MD5 列表）→ 逐块 superfile2 上传 → create 合并。
  // precreate 返回 return_type 2 表示秒传命中，跳过上传步骤。rtype 3 表示同名时覆盖。
  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final path = _join(parentId, name);
    const block = 4 * 1024 * 1024;
    final blocks = <String>[
      for (var i = 0; i < bytes.length || i == 0; i += block)
        md5.convert(bytes.sublist(i, i + block > bytes.length ? bytes.length : i + block)).toString(),
    ];
    final blockList = jsonEncode(blocks);
    final pre = await _post('$_api/file', {'method': 'precreate'}, {
      'path': path,
      'size': '${bytes.length}',
      'isdir': '0',
      'autoinit': '1',
      'rtype': '3',
      'block_list': blockList,
    });
    final uploadId = str(pre['uploadid']);
    if (intOf(pre['return_type']) != 2 && uploadId.isNotEmpty) {
      for (var i = 0; i * block < bytes.length || i == 0; i++) {
        final end = (i + 1) * block > bytes.length ? bytes.length : (i + 1) * block;
        final part = buildMultipart({}, {'file': (name, bytes.sublist(i * block, end))});
        final r = await cloudRequest('POST', 'https://d.pcs.baidu.com/rest/2.0/pcs/superfile2',
            headers: {'User-Agent': _ua},
            query: {
              'method': 'upload',
              'access_token': _token2,
              'type': 'tmpfile',
              'path': path,
              'uploadid': uploadId,
              'partseq': '$i',
            },
            bytes: part.body,
            contentType: part.contentType);
        final m = r.map;
        if (m['md5'] == null && intOf(m['errno']) != 0) throw CloudException(_error(m));
        if (end >= bytes.length) break;
      }
    }
    await _post('$_api/file', {'method': 'create'}, {
      'path': path,
      'size': '${bytes.length}',
      'isdir': '0',
      'rtype': '3',
      'uploadid': uploadId,
      'block_list': blockList,
    });
  }

  // ---- 文件管理：filemanager 接口按路径操作，文件 id（fs_id）在改名、移动后保持不变。

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  /// 用 filemetas 由 fs_id 查出文件的完整路径。
  Future<String> _pathOf(String fileId) async {
    final m = await _get('/multimedia', {'method': 'filemetas', 'fsids': '[$fileId]'});
    final list = m['list'];
    final meta = list is List ? list.firstWhere((e) => e is Map && str(e['fs_id']) == fileId, orElse: () => null) : null;
    final path = str(dig(meta, ['path']));
    if (path.isEmpty) throw const CloudException('file not found');
    return path;
  }

  /// 调用 filemanager（同步执行，重名时失败而不是覆盖）；批量结果里单项出错也视为失败。
  Future<void> _manage(String opera, List<Object> filelist) async {
    final m = await _post('$_api/file', {'method': 'filemanager', 'opera': opera},
        {'async': '0', 'ondup': 'fail', 'filelist': jsonEncode(filelist)});
    for (final e in (m['info'] as List? ?? const [])) {
      if (e is Map && intOf(e['errno']) != 0) throw CloudException(_error(Map<String, dynamic>.from(e)));
    }
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    final path = await _pathOf(fileId);
    await _manage('rename', [
      {'path': path, 'newname': newName},
    ]);
    return fileId;
  }

  // 百度删除默认进回收站。
  @override
  Future<void> deleteRaw(String fileId) async => _manage('delete', [await _pathOf(fileId)]);

  // 文件夹 id 就是完整路径，改名、移动后 id 随之改变。
  @override
  Future<String> renameFolderRaw(String folderId, String newName) async {
    final slash = folderId.lastIndexOf('/');
    final dir = slash <= 0 ? '/' : folderId.substring(0, slash);
    if (folderId.substring(slash + 1) == newName) return folderId;
    await _manage('rename', [
      {'path': folderId, 'newname': newName},
    ]);
    return _join(dir, newName);
  }

  @override
  Future<void> deleteFolderRaw(String folderId) => _manage('delete', [folderId]);

  @override
  Future<String> moveFolderRaw(String folderId, String parentId) async {
    final slash = folderId.lastIndexOf('/');
    final dir = slash <= 0 ? '/' : folderId.substring(0, slash);
    final name = folderId.substring(slash + 1);
    final target = parentId.length > 1 && parentId.endsWith('/') ? parentId.substring(0, parentId.length - 1) : parentId;
    if (dir == target) return folderId;
    await _manage('move', [
      {'path': folderId, 'dest': target, 'newname': name},
    ]);
    return _join(target, name);
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    final path = await _pathOf(fileId);
    final slash = path.lastIndexOf('/');
    final dir = slash <= 0 ? '/' : path.substring(0, slash);
    final target = folderId.length > 1 && folderId.endsWith('/') ? folderId.substring(0, folderId.length - 1) : folderId;
    if (dir == target) return fileId;
    await _manage('move', [
      {'path': path, 'dest': target, 'newname': path.substring(slash + 1)},
    ]);
    return fileId;
  }
}
