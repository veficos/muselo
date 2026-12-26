import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../drive.dart';
import '../http.dart';
import '../models.dart';
import '../oss.dart';

// PikPak：账号密码登录。
// - 客户端 client id / secret 只能在编译时用 `--dart-define` 提供。
// - 获取下载地址需要验证码签名参数（客户端版本、包名、逗号分隔的签名盐）；未提供时不带验证码令牌直接读取文件链接。
// - 服务在部分地区不可用，会返回错误 4126。
// - 上传先按 GCID 秒传，未命中时用服务端下发的 OSS 临时凭据 PutObject。
const _envClientId = String.fromEnvironment('MUSELO_PIKPAK_CLIENT_ID');
const _envClientSecret = String.fromEnvironment('MUSELO_PIKPAK_CLIENT_SECRET');
const _envVersion = String.fromEnvironment('MUSELO_PIKPAK_CLIENT_VERSION');
const _envPackage = String.fromEnvironment('MUSELO_PIKPAK_PACKAGE_NAME');
const _envSalts = String.fromEnvironment('MUSELO_PIKPAK_CAPTCHA_SALTS');
const _user = 'https://user.mypikpak.com';
const _drive = 'https://api-drive.mypikpak.com/drive/v1';

const _versionField = 'clientVersion';
const _packageField = 'packageName';
const _saltsField = 'captchaSalts';

/// 开发者应用参数，只来自编译时 `--dart-define`。
const _config = <String, String>{clientIdField: _envClientId, clientSecretField: _envClientSecret, _versionField: _envVersion, _packageField: _envPackage, _saltsField: _envSalts};

/// PikPak 的来源描述：先申请登录验证码令牌再用账号密码登录；每次登录生成新的设备 id。
final pikpakProvider = CloudProviderInfo(
  id: 'pikpak',
  supportsBackup: true,
  config: _config,
  requiredConfig: const [clientIdField, clientSecretField],
  login: PasswordLogin((cfg, username, password) async {
    final deviceId = randomHex(16);
    final captcha = await cloudRequest('POST', '$_user/v1/shield/captcha/init', headers: _base(deviceId), json: {
      'client_id': cfg[clientIdField],
      'action': 'POST:$_user/v1/auth/signin',
      'device_id': deviceId,
      'meta': {'username': username},
    });
    final token = str(captcha.map['captcha_token']);
    if (token.isEmpty) throw CloudException(_error(captcha.map, captcha.status));
    final r = await cloudRequest('POST', '$_user/v1/auth/signin', headers: {..._base(deviceId), 'X-Captcha-Token': token}, json: {
      'client_id': cfg[clientIdField],
      'client_secret': cfg[clientSecretField],
      'username': username,
      'password': password,
      'captcha_token': token,
    });
    final auth = _auth(r, deviceId, null);
    return CloudLoginResult(auth, userId: str(r.map['sub']), name: username);
  }),
  create: (a) => PikPak(a, _config),
);

Map<String, String> _base(String deviceId) => {'X-Device-Id': deviceId, 'User-Agent': desktopUserAgent};

/// 错误描述；地区封禁（4126 / AccessProhibited）统一成固定文案，便于识别。
String _error(Map<String, dynamic> m, int status) {
  if (intOf(m['error_code']) == 4126 || m['error_description'] == 'AccessProhibited') return 'AccessProhibited (4126)';
  return str(m['error_description'] ?? m['error'] ?? 'HTTP $status');
}

/// 解析令牌响应并附上设备 id 与用户 sub。传入 [oldRefresh] 表示刷新：失败抛 [CloudAuthExpired]。
Map<String, dynamic> _auth(CloudResponse r, String deviceId, String? oldRefresh) {
  final m = r.map;
  if (m['access_token'] == null) {
    if (oldRefresh != null) throw CloudAuthExpired(_error(m, r.status));
    throw CloudException(_error(m, r.status));
  }
  return {
    'accessToken': m['access_token'],
    'refreshToken': m['refresh_token'] ?? oldRefresh,
    'expiresAt': expiresAtFrom(m['expires_in'], fallbackSeconds: 7200),
    'deviceId': deviceId,
    'sub': str(m['sub']),
  };
}

/// PikPak 的 [CloudDrive] 实现，根目录 id 为空串。
class PikPak extends CloudDrive {
  PikPak(super.account, super.config);

  @override
  String get rootId => '';

  String get _deviceId => str(account.auth['deviceId']);

  Map<String, String> get _h => {..._base(_deviceId), 'Authorization': 'Bearer ${account.auth['accessToken']}'};

  Map<String, dynamic> _check(CloudResponse r) {
    if (r.status == 401) throw const CloudAuthExpired();
    final m = r.map;
    if (!r.ok || str(m['error']).isNotEmpty) throw CloudException(_error(m, r.status));
    return m;
  }

  @override
  Future<void> refreshRaw() async {
    final rt = account.auth['refreshToken'];
    if (rt is! String || rt.isEmpty) throw const CloudAuthExpired();
    final r = await cloudRequest('POST', '$_user/v1/auth/token', headers: _base(_deviceId), json: {
      'client_id': config[clientIdField],
      'refresh_token': rt,
      'grant_type': 'refresh_token',
    });
    account.auth = _auth(r, _deviceId, rt);
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    var pageToken = '';
    do {
      final m = _check(await cloudRequest('GET', '$_drive/files', headers: _h, query: {
        if (folderId.isNotEmpty) 'parent_id': folderId,
        'limit': '100',
        'page_token': pageToken,
        'thumbnail_size': 'SIZE_MEDIUM',
        'with_audit': 'true',
        'filters': '{"trashed":{"eq":false},"phase":{"eq":"PHASE_TYPE_COMPLETE"}}',
      }));
      for (final e in (m['files'] as List? ?? const [])) {
        if (e is! Map) continue;
        out.add(CloudFile(
          id: str(e['id']),
          name: str(e['name']),
          isDir: e['kind'] == 'drive#folder',
          size: intOf(e['size']),
        ));
      }
      pageToken = str(m['next_page_token']);
    } while (pageToken.isNotEmpty);
    return out;
  }

  /// 为已登录状态下的 [action]（`方法:路径`）申请验证码令牌；未配置签名参数或申请失败时返回 null。
  ///
  /// 签名：`clientId+版本+包名+设备id+时间戳` 依次拼接每个盐后做 MD5，结果加 `1.` 前缀。
  Future<String?> _captchaToken(String action) async {
    final salts = (config[_saltsField] ?? '').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final version = config[_versionField] ?? '';
    final package = config[_packageField] ?? '';
    if (salts.isEmpty || version.isEmpty || package.isEmpty) return null;
    final clientId = config[clientIdField] ?? '';
    final ts = '${DateTime.now().millisecondsSinceEpoch}';
    var s = '$clientId$version$package$_deviceId$ts';
    for (final salt in salts) {
      s = md5.convert(utf8.encode(s + salt)).toString();
    }
    // 已登录操作申请验证码时必须带账号授权头
    final r = await cloudRequest('POST', '$_user/v1/shield/captcha/init', headers: _h, json: {
      'client_id': clientId,
      'action': action,
      'device_id': _deviceId,
      'meta': {
        'captcha_sign': '1.$s',
        'client_version': version,
        'package_name': package,
        'user_id': str(account.auth['sub']),
        'timestamp': ts,
      },
    });
    final token = str(r.map['captcha_token']);
    return token.isEmpty ? null : token;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final id = Uri.encodeComponent(fileId);
    final captcha = await _captchaToken('GET:/drive/v1/files/$id');
    final m = _check(await cloudRequest('GET', '$_drive/files/$id',
        headers: {..._h, 'X-Captcha-Token': ?captcha}, query: {'thumbnail_size': 'SIZE_LARGE'}));
    var url = '';
    for (final media in (m['medias'] as List? ?? const [])) {
      url = str(dig(media, ['link', 'url']));
      if (url.isNotEmpty) break;
    }
    // 优先用 medias 里的播放链接，没有时退回 web_content_link
    if (url.isEmpty) url = str(m['web_content_link']);
    if (url.isEmpty) throw const CloudException('no download url');
    return CloudLink(url, headers: const {'User-Agent': desktopUserAgent}, expires: DateTime.now().add(const Duration(minutes: 30)));
  }

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  /// 读取文件元信息（含 parent_id）；与取链接用同一个接口，所以同样尽量带上验证码令牌。
  Future<Map<String, dynamic>> _info(String fileId) async {
    final id = Uri.encodeComponent(fileId);
    final captcha = await _captchaToken('GET:/drive/v1/files/$id');
    return _check(await cloudRequest('GET', '$_drive/files/$id', headers: {..._h, 'X-Captcha-Token': ?captcha}));
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    // PikPak 允许同一文件夹下重名，服务端不会拦截，先在所在文件夹里查重
    final parent = str((await _info(fileId))['parent_id']);
    final siblings = await listRaw(parent);
    if (siblings.any((f) => f.id != fileId && f.name == newName)) throw CloudException('file exists: $newName');
    _check(await cloudRequest('PATCH', '$_drive/files/${Uri.encodeComponent(fileId)}', headers: _h, json: {'name': newName}));
    return fileId;
  }

  @override
  Future<void> deleteRaw(String fileId) async {
    // 放进回收站，不做永久删除
    _check(await cloudRequest('POST', '$_drive/files:batchTrash', headers: _h, json: {'ids': [fileId]}));
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    if (str((await _info(fileId))['parent_id']) == folderId) return fileId;
    _check(await cloudRequest('POST', '$_drive/files:batchMove', headers: _h, json: {
      'ids': [fileId],
      'to': {'parent_id': folderId},
    }));
    return fileId;
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final m = _check(await cloudRequest('POST', '$_drive/files', headers: _h, json: {
      'kind': 'drive#folder',
      'name': name,
      if (parentId.isNotEmpty) 'parent_id': parentId,
    }));
    final id = str(dig(m, ['file', 'id']) ?? m['id']);
    if (id.isEmpty) throw const CloudException('no folder id');
    return id;
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    // PikPak 上传同名文件不会覆盖，先把旧文件移入回收站
    if (existing != null) {
      _check(await cloudRequest('POST', '$_drive/files:batchTrash', headers: _h, json: {'ids': [existing.id]}));
    }
    final captcha = await _captchaToken('POST:/drive/v1/files');
    final m = _check(await cloudRequest('POST', '$_drive/files', headers: {..._h, 'X-Captcha-Token': ?captcha}, json: {
      'kind': 'drive#file',
      'name': name,
      'size': '${bytes.length}',
      'hash': pikpakGcid(bytes),
      'upload_type': 'UPLOAD_TYPE_RESUMABLE',
      'objProvider': {'provider': 'UPLOAD_TYPE_UNKNOWN'},
      if (parentId.isNotEmpty) 'parent_id': parentId,
      'folder_type': 'NORMAL',
    }));
    final params = dig(m, ['resumable', 'params']);
    // 响应里没有 resumable 参数，说明服务端已有相同内容，秒传完成
    if (params is! Map) return;
    final cred = OssCredential(
      endpoint: str(params['endpoint']),
      accessKeyId: str(params['access_key_id']),
      accessKeySecret: str(params['access_key_secret']),
      securityToken: str(params['security_token']),
    );
    final bucket = str(params['bucket']);
    final key = str(params['key']);
    if (cred.endpoint.isEmpty || bucket.isEmpty || key.isEmpty) throw const CloudException('upload init failed');
    await ossPutObject(cred, bucket, key, bytes);
  }
}

/// 计算 PikPak 的文件哈希（GCID），返回大写十六进制。
///
/// 把文件按块切分，各块 SHA-1 依次拼接后再取一次 SHA-1。块大小从 256 KiB 起倍增，
/// 直到块数不超过 512 或块大小达到 2 MiB。
String pikpakGcid(List<int> bytes) {
  var block = 0x40000;
  while (bytes.length / block > 0x200 && block < 0x200000) {
    block <<= 1;
  }
  final out = <int>[];
  for (var i = 0; i < bytes.length; i += block) {
    out.addAll(sha1.convert(bytes.sublist(i, i + block > bytes.length ? bytes.length : i + block)).bytes);
  }
  return sha1.convert(out).toString().toUpperCase();
}
