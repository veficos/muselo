import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../drive.dart';
import '../http.dart';
import '../models.dart';

/// 百度网盘（xpan 开放平台）。需要百度网盘开放平台应用的 AppKey 与 SecretKey，以及注册的回调地址。
/// 文件夹 id 是完整路径（根目录为 /），文件 id 是 fs_id。
const _envClientId = String.fromEnvironment('MUSELO_BAIDU_APP_KEY');
const _envClientSecret = String.fromEnvironment('MUSELO_BAIDU_SECRET_KEY');
const _envRedirect = String.fromEnvironment('MUSELO_BAIDU_REDIRECT_URI', defaultValue: 'http://localhost');
const _ua = 'pan.baidu.com';
const _api = 'https://pan.baidu.com/rest/2.0/xpan';

/// 开发者应用参数，只来自编译时 --dart-define
const _config = <String, String>{clientIdField: _envClientId, clientSecretField: _envClientSecret, redirectUriField: _envRedirect};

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
      // 每次都要求重新登录，可用百度网盘 App 扫码，便于切换账号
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

String _error(Map<String, dynamic> m) =>
    str(m['error_description'] ?? m['errmsg'] ?? m['show_msg'] ?? (m['errno'] != null ? 'errno ${m['errno']}' : 'error'));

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
    // dlink 会 302 到 *.baidupcs.com，跟随时也要带同样的 User-Agent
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
    // -8：文件夹已存在
    if (intOf(r.map['errno']) != -8) _check(r);
    return path;
  }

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
}
