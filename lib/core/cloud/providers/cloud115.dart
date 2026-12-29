import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../drive.dart';
import '../http.dart';
import '../models.dart';
import '../oss.dart';

// 115 网盘（开放平台）。
// - 登录：扫码（设备码 + PKCE），只需要开放平台应用的 App ID，不需要 secret。
// - 文件 id：形如 `<fid>|<pick_code>`，下载需要 pick_code，文件夹只用 fid。
// - 上传：先按 SHA-1 尝试秒传，未命中再用服务端下发的 OSS 临时凭据 PutObject（附带 115 的回调参数）。
const _envClientId = String.fromEnvironment('MUSELO_115_APP_ID');
const _api = 'https://proapi.115.com';

/// 开发者应用参数，只来自编译时 `--dart-define`。
const _config = <String, String>{clientIdField: _envClientId};

/// 115 网盘的来源描述：扫码登录，支持备份。
final cloud115Provider = CloudProviderInfo(
  id: 'cloud115',
  supportsBackup: true,
  config: _config,
  requiredConfig: const [clientIdField],
  login: QrLogin(_Qr115.start),
  create: (a) => Cloud115(a, _config),
);

/// 一次扫码登录会话：持有二维码内容与轮询所需的 uid/time/sign，以及 PKCE verifier。
class _Qr115 extends QrSession {
  _Qr115(this.content, this.uid, this.time, this.sign, this.pkce) : _started = DateTime.now();
  @override
  final String content;
  final String uid, time, sign;
  final Pkce pkce;
  final DateTime _started;

  /// 二维码会话的最长等待时间，超时后 [poll] 直接报过期。
  static const _lifetime = Duration(minutes: 5);

  static Future<QrSession> start() async {
    const cfg = _config;
    final pkce = Pkce.create();
    // 115 的 code_challenge_method 写作 `sha256`，不是标准的 S256
    final r = await cloudRequest('POST', 'https://passportapi.115.com/open/authDeviceCode', form: {
      'client_id': cfg[clientIdField]!,
      'code_challenge': pkce.challenge,
      'code_challenge_method': 'sha256',
    });
    final d = r.map['data'];
    if (d is! Map || d['qrcode'] == null) throw CloudException(str(r.map['message'] ?? 'HTTP ${r.status}'));
    return _Qr115(str(d['qrcode']), str(d['uid']), str(d['time']), str(d['sign']), pkce);
  }

  @override
  Future<(QrState, CloudLoginResult?)> poll() async {
    if (DateTime.now().difference(_started) > _lifetime) return (QrState.expired, null);
    final r = await cloudRequest('GET', 'https://qrcodeapi.115.com/get/status/', query: {'uid': uid, 'time': time, 'sign': sign},
        timeout: const Duration(seconds: 40));
    final m = r.map;
    final status = intOf(dig(m, ['data', 'status']));
    // status：0 等待、1 已扫码、2 已确认、负数为取消/过期；state==0 时 status 0 也表示失效
    if (status == 0 && m['state'] == 0) return (QrState.expired, null);
    if (status == 1) return (QrState.scanned, null);
    if (status < 0) return (QrState.expired, null);
    if (status != 2) return (QrState.waiting, null);
    final t = await cloudRequest('POST', 'https://passportapi.115.com/open/deviceCodeToToken', form: {'uid': uid, 'code_verifier': pkce.verifier});
    final auth = _auth(t, null);
    final u = await cloudRequest('GET', '$_api/open/user/info', headers: {'Authorization': 'Bearer ${auth['accessToken']}'});
    final ud = u.map['data'];
    final userId = str(dig(ud, ['user_id']));
    if (intOf(u.map['code']) != 0 || !RegExp(r'^[1-9][0-9]*$').hasMatch(userId)) {
      throw CloudException(str(u.map['message'] ?? 'HTTP ${u.status}'));
    }
    // 防止令牌与用户信息对不上（例如并发扫码），两者不一致时拒绝登录
    final tokenUser = str(dig(t.map, ['data', 'user_id']));
    if (tokenUser.isNotEmpty && tokenUser != userId) throw const CloudException('user mismatch');
    return (QrState.done, CloudLoginResult(auth, userId: userId, name: str(dig(ud, ['user_name']))));
  }
}

/// 解析令牌响应。传入 [oldRefresh] 表示这是刷新请求：失败时抛 [CloudAuthExpired]，成功但未下发新
/// refresh token 时沿用旧的。
Map<String, dynamic> _auth(CloudResponse r, String? oldRefresh) {
  final m = r.map;
  final d = m['data'];
  if (d is! Map || d['access_token'] == null) {
    final msg = str(m['message'] ?? m['error'] ?? 'HTTP ${r.status}');
    if (oldRefresh != null) throw CloudAuthExpired(msg);
    throw CloudException(msg);
  }
  return {
    'accessToken': d['access_token'],
    'refreshToken': d['refresh_token'] ?? oldRefresh,
    'expiresAt': expiresAtFrom(d['expires_in'], fallbackSeconds: 7200),
  };
}

/// 115 网盘的 [CloudDrive] 实现，所有 API 请求经 [_req] 串行限速。
class Cloud115 extends CloudDrive {
  Cloud115(super.account, super.config);

  @override
  String get rootId => '0';

  /// 开放平台限制调用频率：所有实例共享一个队列，相邻请求至少间隔 1 秒。
  static DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  static Future<void> _queue = Future.value();

  Future<CloudResponse> _req(String method, String path, {Map<String, String>? query, Map<String, String>? form, Map<String, String>? headers}) {
    final done = Completer<CloudResponse>();
    _queue = _queue.then((_) async {
      final wait = const Duration(milliseconds: 1000) - DateTime.now().difference(_last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      _last = DateTime.now();
      try {
        done.complete(await cloudRequest(method, '$_api$path',
            query: query, form: form, headers: {'Authorization': 'Bearer ${account.auth['accessToken']}', ...?headers}));
      } catch (e, s) {
        done.completeError(e, s);
      }
    });
    return done.future;
  }

  /// 统一校验响应：401 视为登录失效，429 为限流，其余错误标志（code/state/errno/error）抛异常；返回 `data` 字段。
  dynamic _data(CloudResponse r) {
    final m = r.map;
    final code = intOf(m['code']);
    if (r.status == 401 || code == 401) throw const CloudAuthExpired();
    if (r.status == 429) throw const CloudException('rate limited');
    if (code != 0 || m['state'] == false || intOf(m['errno']) != 0 || m['error'] == true) throw CloudException(str(m['message'] ?? m['error'] ?? 'HTTP ${r.status}'));
    return m['data'];
  }

  @override
  Future<void> refreshRaw() async {
    final rt = account.auth['refreshToken'];
    if (rt is! String || rt.isEmpty) throw const CloudAuthExpired();
    final r = await cloudRequest('POST', 'https://passportapi.115.com/open/refreshToken', form: {'refresh_token': rt});
    account.auth = _auth(r, rt);
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    var offset = 0;
    final seen = <String>{};
    while (true) {
      final r = await _req('GET', '/open/ufile/files', query: {
        'cid': folderId,
        'limit': '200',
        'offset': '$offset',
        'cur': '1',
        'show_dir': '1',
      });
      final d = _data(r);
      final list = d is List ? d : const [];
      var added = 0;
      for (final e in list) {
        if (e is! Map) continue;
        if (!seen.add(str(e['fid']))) continue;
        added++;
        final isDir = str(e['fc']) == '0';
        final pc = str(e['pc'] ?? e['pick_code']);
        final fid = str(e['fid']);
        out.add(CloudFile(
          id: isDir || pc.isEmpty ? fid : '$fid|$pc',
          name: str(e['fn']),
          isDir: isDir,
          size: intOf(e['fs']),
        ));
      }
      offset += list.length;
      // count 字段可能缺失或是字符串，只按是否满页判断还有没有下一页；整页都是重复项时也停止，避免死循环
      if (list.length < 200 || added == 0) break;
    }
    return out;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final idx = fileId.indexOf('|');
    var pc = idx < 0 ? '' : fileId.substring(idx + 1);
    if (pc.isEmpty) {
      final info = _data(await _req('GET', '/open/folder/get_info', query: {'file_id': fileId}));
      pc = str(dig(info, ['pick_code']));
    }
    // 下载地址与申请时的 User-Agent 绑定，播放时必须带同一个 UA，否则会被拒绝
    final d = _data(await _req('POST', '/open/ufile/downurl', form: {'pick_code': pc}, headers: {'User-Agent': desktopUserAgent}));
    if (d is! Map || d.isEmpty) throw const CloudException('no download url');
    final url = str(dig(d.values.first, ['url', 'url']));
    if (url.isEmpty) throw const CloudException('no download url');
    return CloudLink(url, headers: const {'User-Agent': desktopUserAgent}, expires: DateTime.now().add(const Duration(minutes: 30)));
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final d = _data(await _req('POST', '/open/folder/add', form: {'pid': parentId, 'file_name': name}));
    final id = str(dig(d, ['file_id']));
    if (id.isEmpty) throw const CloudException('no folder id');
    return id;
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    // 115 上传同名文件不会覆盖，先把旧文件删掉（进回收站）
    if (existing != null) {
      final fid = existing.id.split('|').first;
      _data(await _req('POST', '/open/ufile/delete', form: {'file_ids': fid, 'parent_id': parentId}));
    }
    final fileId = sha1.convert(bytes).toString().toUpperCase();
    final preId = sha1.convert(bytes.length > _preSize ? bytes.sublist(0, _preSize) : bytes).toString().toUpperCase();
    final fields = {
      'file_name': name,
      'file_size': '${bytes.length}',
      'target': 'U_1_$parentId',
      'fileid': fileId,
      'preid': preId,
      'topupload': '0',
    };
    var init = _data(await _req('POST', '/open/upload/init', form: fields));
    // 秒传二次校验：服务端指定一个字节区间（含两端），需回传该区间的 SHA-1
    final signKey = str(dig(init, ['sign_key']));
    final signCheck = str(dig(init, ['sign_check']));
    if (signKey.isNotEmpty && signCheck.isNotEmpty) {
      final range = signCheck.split('-').map(int.tryParse).toList();
      final start = range.first ?? 0;
      final end = range.length > 1 ? (range[1] ?? start) : start;
      if (start < 0 || end >= bytes.length || end < start) throw const CloudException('bad sign_check');
      final val = sha1.convert(bytes.sublist(start, end + 1)).toString().toUpperCase();
      init = _data(await _req('POST', '/open/upload/init', form: {...fields, 'sign_key': signKey, 'sign_val': val}));
    }
    if (init is! Map) throw const CloudException('upload init failed');
    // status 2：服务端已有相同文件，秒传完成
    if (intOf(init['status']) == 2) return;
    final bucket = str(init['bucket']);
    final object = str(init['object']);
    if (bucket.isEmpty || object.isEmpty) throw const CloudException('upload init failed');
    var token = _data(await _req('GET', '/open/upload/get_token'));
    if (token is List) token = token.isEmpty ? null : token.first;
    final cred = OssCredential(
      endpoint: str(dig(token, ['endpoint'])),
      accessKeyId: str(dig(token, ['AccessKeyId'])),
      // 接口返回的字段名确实拼作 AccessKeySecrett，同时兼容正确拼写
      accessKeySecret: str(dig(token, ['AccessKeySecrett']) ?? dig(token, ['AccessKeySecret'])),
      securityToken: str(dig(token, ['SecurityToken'])),
    );
    if (cred.endpoint.isEmpty || cred.accessKeyId.isEmpty || cred.accessKeySecret.isEmpty) {
      throw const CloudException('upload token failed');
    }
    final cb = init['callback'];
    await ossPutObject(cred, bucket, object, bytes,
        callback: _ossParam(cb is Map ? cb['callback'] : cb),
        callbackVar: _ossParam(cb is Map ? cb['callback_var'] : init['callback_var']));
  }

  // ---- 文件管理。115 允许同一文件夹下重名，所以改名、移动前先列出目标文件夹自行检查重名；删除进回收站。

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  /// 查询文件名与所在文件夹 id；paths 是从根到上级的路径链，取最后一项作为上级（取不到时为空串）。
  Future<(String, String)> _info(String fid) async {
    final d = _data(await _req('GET', '/open/folder/get_info', query: {'file_id': fid}));
    final paths = dig(d, ['paths']);
    final parent = paths is List && paths.isNotEmpty ? str(dig(paths.last, ['file_id'])) : '';
    return (str(dig(d, ['file_name'])), parent);
  }

  /// 列出文件夹 [folderId]，返回（[fid] 是否在其中, 除 [fid] 外是否已有名为 [name] 的项）。
  Future<(bool, bool)> _scan(String folderId, String name, String fid) async {
    var inside = false, taken = false;
    for (final f in await listRaw(folderId)) {
      if (f.id.split('|').first == fid) {
        inside = true;
      } else if (name.isNotEmpty && f.name == name) {
        taken = true;
      }
    }
    return (inside, taken);
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    final fid = fileId.split('|').first;
    final (_, parent) = await _info(fid);
    if (parent.isNotEmpty) {
      // 只有确认文件确实在这个文件夹里时才按其判断重名，避免 paths 含义不符时误报。
      final (inside, taken) = await _scan(parent, newName, fid);
      if (inside && taken) throw CloudException('$newName already exists');
    }
    _data(await _req('POST', '/open/ufile/update', form: {'file_id': fid, 'file_name': newName}));
    return fileId;
  }

  @override
  Future<void> deleteRaw(String fileId) async {
    _data(await _req('POST', '/open/ufile/delete', form: {'file_ids': fileId.split('|').first}));
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    final fid = fileId.split('|').first;
    final (name, _) = await _info(fid);
    final (inside, taken) = await _scan(folderId, name, fid);
    if (inside) return fileId;
    if (taken) throw CloudException('$name already exists');
    _data(await _req('POST', '/open/ufile/move', form: {'file_ids': fid, 'to_cid': folderId}));
    return fileId;
  }

  /// preid 只取文件前 128 KiB 计算 SHA-1。
  static const _preSize = 128 * 1024;

  /// OSS 回调头必须是 base64；接口可能给 JSON 对象、JSON 文本或已经编码好的值，统一转换。
  static String _ossParam(dynamic v) {
    if (v == null) return '';
    if (v is Map) return base64.encode(utf8.encode(jsonEncode(v)));
    final s = str(v).trim();
    return s.startsWith('{') ? base64.encode(utf8.encode(s)) : s;
  }
}
