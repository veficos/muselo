import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

import '../../../utils/secp256k1.dart';
import '../drive.dart';
import '../http.dart';
import '../models.dart';

// 阿里云盘（网页登录）：在应用内打开阿里云盘官方登录页，拦截登录回调取得授权码，换取网页版令牌后
// 用网页版接口浏览与取直链，不需要开发者应用。
//
// 网页版接口要求设备会话：登录时在本机生成 secp256k1 设备密钥（只保存在账号凭据里），用公钥创建会话；
// 之后每个请求都带设备 id 与对 `:<设备 id>:<用户 id>:0` 的签名。会话约 30 分钟失效，失效或签名被拒时重新创建。

const _api = 'https://api.aliyundrive.com';
const _authorizeUrl = 'https://auth.aliyundrive.com/v2/oauth/authorize';
const _refreshUrl = 'https://auth.aliyundrive.com/v2/account/token';
const _userUrl = 'https://user.aliyundrive.com/v2/user/get';
const _site = 'https://www.aliyundrive.com';
const _referer = '$_site/';

/// 阿里云盘官网网页版自己的客户端 id（公开写在官网登录页的配置里，并非开发者应用凭据）。
const _webClientId = '25dzX3vbYqktVxyX';

/// 官网登录回调的主机与路径；新域名 alipan.com 与旧域名都可能出现。
const _callbackHosts = {'www.aliyundrive.com', 'www.alipan.com'};
const _callbackPath = '/sign/callback';

/// 设备会话的本地有效期按 29 分钟计（服务端约 30 分钟），留出余量提前续期。
const _sessionLifetime = Duration(minutes: 29);

/// 阿里云盘（网页登录）的描述。
final aliyunWebProvider = CloudProviderInfo(
  id: 'aliyunweb',
  supportsBackup: true,
  login: WebLogin(
    startUrlFor: (nonce) => Uri.parse(_authorizeUrl).replace(queryParameters: {
      'login_type': 'custom',
      'response_type': 'code',
      'redirect_uri': '$_site$_callbackPath',
      'client_id': _webClientId,
      // 官网要求 state 是带 origin 的 JSON，回调时原样带回；其中放入本次登录的随机串用于校验。
      'state': jsonEncode({'origin': _referer, 'muselo': nonce}),
    }).toString(),
    intercept: _interceptCallback,
  ),
  create: AliyunWebDrive.new,
  // 文件 id 为「盘 id:文件 id」，盘 id 是账号自己的备份盘或资源库。
  ownsFile: (account, fileId) {
    final idx = fileId.indexOf(':');
    if (idx <= 0) return false;
    final drive = fileId.substring(0, idx);
    return drive == str(account.auth['driveId']) || drive == str(account.auth['resourceDriveId']);
  },
);

/// 拦截官网登录回调：校验 state 中的随机串后用授权码登录；不是回调地址时返回 null 放行。
Future<CloudLoginResult>? _interceptCallback(Uri url, String nonce) {
  if (url.scheme != 'https' || !_callbackHosts.contains(url.host) || url.path != _callbackPath) return null;
  final q = url.queryParameters;
  String? returned;
  try {
    final state = jsonDecode(q['state'] ?? '');
    if (state is Map) returned = str(state['muselo']);
  } catch (_) {}
  if (returned != nonce) return Future.error(const CloudException('state mismatch'));
  final code = q['code'] ?? '';
  if (code.isEmpty) return Future.error(CloudException(q['error_description'] ?? q['error'] ?? 'no code'));
  return _login(code);
}

/// 用授权码换取令牌，生成设备密钥并创建会话，再读取用户信息确定默认盘与资源库盘。
Future<CloudLoginResult> _login(String code) async {
  final r = await cloudRequest('POST', '$_api/token/get', json: {'client_id': _webClientId, 'code': code});
  final token = _tokenAuth(_tokenInfo(r));
  final userId = str(token['userId']);
  if (userId.isEmpty) throw const CloudException('no user id');
  final device = AliyunDevice.create();
  final auth = <String, dynamic>{...token, 'deviceId': _newDeviceId(), 'deviceKey': device.privateHex};
  await _createSession(auth);
  final user = await cloudRequest('POST', _userUrl, headers: _signedHeaders(auth), json: {});
  final info = _check(user);
  auth['driveId'] = str(info['default_drive_id']).isNotEmpty ? str(info['default_drive_id']) : str(token['driveId']);
  auth['resourceDriveId'] = str(info['resource_drive_id']);
  if (str(auth['driveId']).isEmpty) throw const CloudException('no drive id');
  final name = str(info['nick_name']).isNotEmpty ? str(info['nick_name']) : str(info['user_name']);
  return CloudLoginResult(auth, userId: userId, name: name);
}

/// 取出令牌字段：响应可能把它们放在 token_info / tokenInfo 中；出错时抛 [CloudException]。
Map<String, dynamic> _tokenInfo(CloudResponse r) {
  final m = r.map;
  if (!r.ok || m['code'] != null && m['access_token'] == null) {
    throw CloudException(str(m['message']).isNotEmpty ? str(m['message']) : str(m['code'] ?? 'HTTP ${r.status}'));
  }
  final nested = m['token_info'] ?? m['tokenInfo'];
  return nested is Map ? Map<String, dynamic>.from(nested) : m;
}

/// 兼容下划线与驼峰两种命名读取字段。
dynamic _field(Map<String, dynamic> m, String snake, String camel) => m[snake] ?? m[camel];

/// 把令牌响应转换成账号凭据中的令牌字段（缺少有效期时按 2 小时计）。
Map<String, dynamic> _tokenAuth(Map<String, dynamic> m) {
  final access = str(_field(m, 'access_token', 'accessToken'));
  if (access.isEmpty) throw const CloudException('no access token');
  return {
    'accessToken': access,
    if (str(_field(m, 'refresh_token', 'refreshToken')).isNotEmpty) 'refreshToken': str(_field(m, 'refresh_token', 'refreshToken')),
    'expiresAt': expiresAtFrom(_field(m, 'expires_in', 'expiresIn'), fallbackSeconds: 7200),
    'userId': str(_field(m, 'user_id', 'userId')),
    'driveId': str(_field(m, 'default_drive_id', 'defaultDriveId')),
  };
}

/// 随机生成 UUID 格式的 id，用作设备 id 与请求 id。
String _newDeviceId() {
  final h = randomHex(16);
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// 网页版接口要求的请求头：令牌、设备 id、设备签名与随机请求 id。
Map<String, String> _signedHeaders(Map<String, dynamic> auth) {
  final device = AliyunDevice.fromHex(str(auth['deviceKey']));
  final deviceId = str(auth['deviceId']);
  return {
    'Authorization': 'Bearer ${auth['accessToken']}',
    'x-device-id': deviceId,
    'x-signature': device.sign(deviceId, str(auth['userId'])),
    'x-request-id': _newDeviceId(),
  };
}

/// 用设备公钥创建（或续期）设备会话；令牌失效时抛 [CloudAuthExpired]。
Future<void> _createSession(Map<String, dynamic> auth) async {
  final device = AliyunDevice.fromHex(str(auth['deviceKey']));
  final r = await cloudRequest('POST', '$_api/users/v1/users/device/create_session',
      headers: _signedHeaders(auth), json: {'deviceName': 'Muselo', 'modelName': 'Muselo', 'pubKey': device.publicHex});
  if (_authError(r)) throw const CloudAuthExpired();
  _check(r);
}

/// 响应是否表示访问令牌失效。
bool _authError(CloudResponse r) {
  final code = r.map['code'];
  return r.status == 401 || code == 'AccessTokenExpired' || code == 'InvalidAccessToken' || code == 'AccessTokenInvalid';
}

/// 响应是否表示设备会话失效或签名被拒，需要重新创建会话。
bool _sessionError(CloudResponse r) {
  final code = r.map['code'];
  return code == 'UserDeviceOffline' || code == 'UserDeviceIllegality' || code == 'DeviceSessionSignatureInvalid';
}

/// 检查业务错误：带 code 且不像正常结果的响应视为失败。
Map<String, dynamic> _check(CloudResponse r) {
  final m = r.map;
  if (!r.ok || m['code'] != null && m['items'] == null && m['file_id'] == null && m['success'] != true) {
    throw CloudException(str(m['message']).isNotEmpty ? str(m['message']) : str(m['code'] ?? 'HTTP ${r.status}'));
  }
  return m;
}

/// 阿里云盘网页版账号的网盘操作。文件 id 形如 `<drive_id>:<file_id>`；根目录列出默认盘的内容，
/// 另有「资源库」虚拟文件夹（资源库盘与默认盘不同时才显示）。
class AliyunWebDrive extends CloudDrive {
  AliyunWebDrive(super.account);

  static const _resourceRoot = 'resource';

  /// 本进程内设备会话的有效期限；为 null 表示尚未创建。
  DateTime? _sessionUntil;

  @override
  String get rootId => 'root';

  String get _driveId => str(account.auth['driveId']);
  String get _resourceDriveId => str(account.auth['resourceDriveId']);

  /// 把文件 id 拆成（盘 id, 盘内文件 id）；根目录与资源库映射到对应盘的 root。
  (String, String) _split(String id) {
    if (id == rootId) return (_driveId, 'root');
    if (id == _resourceRoot) return (_resourceDriveId, 'root');
    final idx = id.indexOf(':');
    return idx < 0 ? (_driveId, id) : (id.substring(0, idx), id.substring(idx + 1));
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final (driveId, parent) = _split(folderId);
    final out = <CloudFile>[
      if (folderId == rootId && _resourceDriveId.isNotEmpty && _resourceDriveId != driveId)
        const CloudFile(id: _resourceRoot, name: '资源库', isDir: true),
    ];
    var marker = '';
    do {
      final m = await _post('/adrive/v3/file/list', {
        'drive_id': driveId,
        'parent_file_id': parent,
        'marker': marker,
        'limit': 100,
        'order_by': 'name',
        'order_direction': 'ASC',
        'all': false,
        'fields': '*',
        'url_expire_sec': 14400,
      });
      for (final e in (m['items'] as List? ?? const [])) {
        if (e is! Map) continue;
        out.add(CloudFile(
          id: '$driveId:${e['file_id']}',
          name: str(e['name']),
          isDir: e['type'] == 'folder',
          size: intOf(e['size']),
        ));
      }
      final next = str(m['next_marker']);
      // 游标没有变化说明服务端在原地打转，停止以免死循环。
      marker = next == marker ? '' : next;
    } while (marker.isNotEmpty);
    return out;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final (driveId, id) = _split(fileId);
    final m = await _post('/v2/file/get_download_url', {'drive_id': driveId, 'file_id': id});
    final url = str(m['cdn_url']).isNotEmpty ? str(m['cdn_url']) : str(m['url']);
    if (url.isEmpty) throw CloudException(str(m['message'] ?? m['code'] ?? 'no download url'));
    return CloudLink(url,
        headers: {'Referer': _referer},
        expires: parseTime(m['expiration']) ?? DateTime.now().add(const Duration(hours: 3)));
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final (driveId, parent) = _split(parentId);
    final m = await _post('/adrive/v2/file/createWithFolders',
        {'drive_id': driveId, 'parent_file_id': parent, 'name': name, 'type': 'folder', 'check_name_mode': 'refuse'});
    return '$driveId:${m['file_id']}';
  }

  // 单分片上传：先创建文件取得预签名地址（命中秒传时直接结束），PUT 数据后再提交完成。
  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final (driveId, parent) = _split(parentId);
    final created = await _post('/adrive/v2/file/createWithFolders', {
      'drive_id': driveId,
      'parent_file_id': parent,
      'name': name,
      'type': 'file',
      'check_name_mode': 'overwrite',
      'size': bytes.length,
      'part_info_list': [
        {'part_number': 1},
      ],
    });
    if (created['rapid_upload'] == true) return;
    final parts = created['part_info_list'];
    final url = parts is List && parts.isNotEmpty ? str(dig(parts.first, ['upload_url'])) : '';
    if (url.isEmpty) throw const CloudException('no upload url');
    // 预签名地址：不带授权头，Content-Type 必须留空；409 表示分片已存在，可继续提交完成。
    final put = await cloudRequest('PUT', url, bytes: bytes, contentType: '');
    if (!put.ok && put.status != 409) throw CloudException('upload HTTP ${put.status}');
    await _post('/v2/file/complete', {'drive_id': driveId, 'file_id': created['file_id'], 'upload_id': created['upload_id']});
  }

  // ---- 文件管理。阿里云盘允许同一文件夹下重名，所以改名、移动前先列出目标文件夹自行检查重名。

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  /// 查询文件的名称与所在文件夹（返回文件夹 id 已带上盘 id 前缀）。
  Future<(String, String)> _info(String fileId) async {
    final (driveId, id) = _split(fileId);
    final m = await _post('/v2/file/get', {'drive_id': driveId, 'file_id': id});
    final parent = str(m['parent_file_id']);
    if (parent.isEmpty) throw const CloudException('file not found');
    return (str(m['name']), '$driveId:$parent');
  }

  /// 文件夹 [folderId] 中除 [fileId] 外已有名为 [name] 的项时抛 [CloudException]。
  Future<void> _refuseDuplicate(String folderId, String name, String fileId) async {
    final (_, self) = _split(fileId);
    for (final f in await listRaw(folderId)) {
      if (f.name == name && _split(f.id).$2 != self) throw CloudException('$name already exists');
    }
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    final (driveId, id) = _split(fileId);
    final (_, parent) = await _info(fileId);
    await _refuseDuplicate(parent, newName, fileId);
    await _post('/v3/file/update', {'drive_id': driveId, 'file_id': id, 'name': newName, 'check_name_mode': 'refuse'});
    return fileId;
  }

  // 放进回收站，成功时返回空响应。
  @override
  Future<void> deleteRaw(String fileId) async {
    final (driveId, id) = _split(fileId);
    await _post('/v2/recyclebin/trash', {'drive_id': driveId, 'file_id': id});
  }

  // 通过 batch 接口移动；只支持同一个盘内移动（默认盘与资源库之间不行）。
  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    final (driveId, id) = _split(fileId);
    final (toDrive, toParent) = _split(folderId);
    if (toDrive != driveId) throw const CloudException('cannot move between drives');
    final (name, parent) = await _info(fileId);
    if (_split(parent).$2 == toParent) return fileId;
    await _refuseDuplicate(folderId, name, fileId);
    final m = await _post('/v3/batch', {
      'resource': 'file',
      'requests': [
        {
          'id': id,
          'method': 'POST',
          'url': '/file/move',
          'headers': {'Content-Type': 'application/json'},
          'body': {'drive_id': driveId, 'file_id': id, 'to_drive_id': driveId, 'to_parent_file_id': toParent},
        },
      ],
    });
    // 每个子请求有自己的 HTTP 状态码，4xx/5xx 表示移动失败。
    final status = intOf(dig(m, ['responses', 0, 'status']));
    if (status < 100 || status >= 400) {
      final body = dig(m, ['responses', 0, 'body']);
      throw CloudException(str(dig(body, ['message']) ?? dig(body, ['code']) ?? 'move failed ($status)'));
    }
    return fileId;
  }

  /// 确保设备会话有效；[force] 为 true 时无条件重新创建。
  Future<void> _ensureSession({bool force = false}) async {
    final until = _sessionUntil;
    if (!force && until != null && DateTime.now().isBefore(until)) return;
    await _createSession(account.auth);
    _sessionUntil = DateTime.now().add(_sessionLifetime);
  }

  /// 发送已签名的接口请求并返回响应 JSON；会话失效时重建会话后重试一次，令牌失效时抛 [CloudAuthExpired]。
  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    await _ensureSession();
    var r = await cloudRequest('POST', '$_api$path', headers: _signedHeaders(account.auth), json: body);
    if (_sessionError(r)) {
      await _ensureSession(force: true);
      r = await cloudRequest('POST', '$_api$path', headers: _signedHeaders(account.auth), json: body);
    }
    if (_authError(r)) throw const CloudAuthExpired();
    return _check(r);
  }

  @override
  Future<void> refreshRaw() async {
    final rt = account.auth['refreshToken'];
    if (rt is! String || rt.isEmpty) throw const CloudAuthExpired();
    final r = await cloudRequest('POST', _refreshUrl, json: {'grant_type': 'refresh_token', 'refresh_token': rt});
    final Map<String, dynamic> token;
    try {
      token = _tokenAuth(_tokenInfo(r));
    } on CloudException {
      throw const CloudAuthExpired();
    }
    // 刷新回来的必须是同一个账号；盘 id 以登录时 user/get 的结果为准，不用令牌响应中的值覆盖。
    final userId = str(token.remove('userId'));
    if (userId.isNotEmpty && userId != str(account.auth['userId'])) throw const CloudAuthExpired();
    token.remove('driveId');
    account.auth = {...account.auth, ...token};
    // 新令牌需要重新创建设备会话。
    _sessionUntil = null;
  }
}

/// 网页版设备密钥：secp256k1 私钥。签名格式为 r‖s（低 S）的十六进制，再加恢复位 `01`。
class AliyunDevice {
  AliyunDevice._(this._d);
  final BigInt _d;

  /// 随机生成一个合法的私钥（1 ≤ d < n）。
  factory AliyunDevice.create() {
    final random = Random.secure();
    while (true) {
      final bytes = List<int>.generate(32, (_) => random.nextInt(256));
      final d = _toBigInt(bytes);
      if (d > BigInt.zero && d < Secp256k1.n) return AliyunDevice._(d);
    }
  }

  /// 从保存的十六进制恢复私钥；数据无效时抛 [CloudAuthExpired]，促使用户重新登录。
  factory AliyunDevice.fromHex(String hex) {
    final d = BigInt.tryParse(hex, radix: 16);
    if (d == null || d <= BigInt.zero || d >= Secp256k1.n) throw const CloudAuthExpired();
    return AliyunDevice._(d);
  }

  String get privateHex => _d.toRadixString(16).padLeft(64, '0');

  /// 未压缩公钥（04‖x‖y）的十六进制。
  String get publicHex => _hex(Secp256k1.publicKey(_d));

  /// 对 `:<设备 id>:<用户 id>:0` 的 SHA-256 摘要签名。
  String sign(String deviceId, String userId) {
    final digest = Uint8List.fromList(sha256.convert(utf8.encode(':$deviceId:$userId:0')).bytes);
    // 传入的是已算好的摘要，不再哈希；k 按 RFC 6979 确定性生成，s 取低 S。
    final (r, s) = Secp256k1.sign(_d, digest);
    return '${r.toRadixString(16).padLeft(64, '0')}${s.toRadixString(16).padLeft(64, '0')}01';
  }

  static BigInt _toBigInt(List<int> bytes) => bytes.fold(BigInt.zero, (v, b) => (v << 8) | BigInt.from(b));

  static String _hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
