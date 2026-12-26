import 'dart:convert';

import '../drive.dart';
import '../http.dart';
import '../models.dart';

// 光鸭云盘。
// 在应用内打开官网让用户自行登录（短信验证码、人机验证都由官网完成），登录后由注入脚本读取官网存在
// localStorage 里的凭据、官网自己的客户端 id 和设备 id。不需要开发者应用，应用里也不写死任何客户端 id。
//
// - 官网账号 SDK 把凭据存在 `credentials_<客户端 id>`，多账号时为 `credentials_<客户端 id>@<sub>`。
// - 业务接口要求带 `did`（官网设备 id，存于 `swangpan_web_device_id`）和 `dt: 4`。
// - 上传需要对象存储令牌和分片流程，目前未实现，所以不支持备份。
const _web = 'https://www.guangyapan.com';
const _account = 'https://account.guangyapan.com';
const _api = 'https://api.guangyapan.com';

/// 官网 localStorage 里业务设备 id 的键。
const _webDeviceKey = 'swangpan_web_device_id';
/// 官网 localStorage 里凭据键的前缀，后接客户端 id。
const _credentialsPrefix = 'credentials_';

/// get_res_download_url 对网页版非会员下载大文件时返回的错误码，遇到后改取点播地址。
const _sizeLimitCode = 254;

/// 注入官网的脚本。
///
/// 官网只有桌面布局，手机宽度下登录框会在屏幕外，所以把视口固定为 1280 宽，让整页缩放进屏幕。
/// 此后每秒扫描一次 localStorage，凭据出现或变化时上报；只上报凭据和设备 id，不读其它数据。
const _userScript =
    '''
(function () {
  if (window.top !== window) return;
  var last = '';
  function viewport() {
    if (!document.head) return;
    var m = document.querySelector('meta[name=viewport]');
    if (!m) {
      m = document.createElement('meta');
      m.name = 'viewport';
      document.head.appendChild(m);
    }
    if (m.content !== 'width=1280') m.content = 'width=1280';
  }
  document.addEventListener('DOMContentLoaded', viewport);
  function scan() {
    viewport();
    try {
      var found = null, deviceId = '';
      for (var i = 0; i < localStorage.length; i++) {
        var k = localStorage.key(i);
        if (k && k.indexOf('$_credentialsPrefix') === 0 && !found) found = {key: k, value: localStorage.getItem(k)};
        if (k && /(^|_)deviceid\$/.test(k)) deviceId = localStorage.getItem(k) || '';
      }
      if (!found) return;
      var msg = JSON.stringify({type: 'guangya', key: found.key, value: found.value,
        did: localStorage.getItem('$_webDeviceKey') || '', deviceId: deviceId});
      if (msg === last || !window.flutter_inappwebview) return;
      last = msg;
      window.flutter_inappwebview.callHandler('muselo', msg);
    } catch (e) {}
  }
  setInterval(scan, 1000);
})();
''';

/// 光鸭云盘的来源描述：网页登录，不支持备份。
final guangyaProvider = CloudProviderInfo(
  id: 'guangya',
  login: WebLogin(startUrl: '$_web/', userAgent: desktopUserAgent, userScript: _userScript, check: _check),
  create: GuangyaDrive.new,
);

/// 从脚本上报的消息里取出凭据，并请求用户信息确认可用；尚未拿到可用凭据时返回 null 继续等待。
Future<CloudLoginResult?> _check(WebLoginState state) async {
  for (final raw in state.messages.reversed) {
    final Map msg;
    try {
      final v = raw is String ? jsonDecode(raw) : raw;
      if (v is! Map || v['type'] != 'guangya') continue;
      msg = v;
    } catch (_) {
      continue;
    }
    final key = str(msg['key']);
    final clientId = key.substring(_credentialsPrefix.length).split('@').first;
    final Map cred;
    try {
      final v = jsonDecode(str(msg['value']));
      if (v is! Map) continue;
      cred = v;
    } catch (_) {
      continue;
    }
    final token = _tokenAuth(cred);
    final did = str(msg['did']);
    if (clientId.isEmpty || token == null || did.isEmpty) continue;
    final auth = <String, dynamic>{
      ...token,
      'clientId': clientId,
      'deviceId': did,
      // 账号服务用的设备 id 由账号 SDK 另行生成，取不到时退回业务设备 id
      'accountDeviceId': str(msg['deviceId']).isNotEmpty ? str(msg['deviceId']) : did,
    };
    final r = await cloudRequest('GET', '$_account/v1/user/me', headers: _accountHeaders(auth));
    if (r.status == 401) return null;
    final me = _data(r.map);
    final userId = str(me['sub'] ?? me['user_id'] ?? me['id'] ?? cred['sub']);
    if (userId.isEmpty) continue;
    auth['userId'] = userId;
    final name = str(me['name'] ?? me['nickname'] ?? me['phone_number']);
    return CloudLoginResult(auth, userId: userId, name: name);
  }
  return null;
}

/// 有 `data` 包装时取其内容，否则返回原对象。
Map _data(Map m) => m['data'] is Map ? m['data'] as Map : m;

/// 从官网凭据或刷新响应中提取令牌字段（兼容蛇形/驼峰命名）；没有访问令牌时返回 null。
Map<String, dynamic>? _tokenAuth(Map m, {String? previousRefresh}) {
  final d = _data(m);
  final access = str(d['access_token'] ?? d['accessToken']);
  if (access.isEmpty) return null;
  final refresh = str(d['refresh_token'] ?? d['refreshToken']);
  final expiresAt = d['expires_at'] != null ? parseTime(d['expires_at'])?.millisecondsSinceEpoch : null;
  return {
    'accessToken': access,
    'refreshToken': refresh.isNotEmpty ? refresh : (previousRefresh ?? ''),
    'expiresAt': expiresAt ?? expiresAtFrom(d['expires_in'] ?? d['expiresIn']),
  };
}

/// 账号服务（account.guangyapan.com）要求的请求头，模仿官网账号 SDK。
Map<String, String> _accountHeaders(Map<String, dynamic> auth, {bool withToken = true}) {
  final device = str(auth['accountDeviceId']);
  return {
    'Accept': '*/*',
    'Origin': _web,
    'Referer': '$_web/',
    'User-Agent': desktopUserAgent,
    'x-client-id': str(auth['clientId']),
    'x-client-version': '0.0.1',
    'x-device-id': device,
    'x-device-sign': 'wdi10.$device${randomHex(16)}',
    'x-protocol-version': '301',
    'x-platform-version': '1',
    if (withToken) 'Authorization': 'Bearer ${auth['accessToken']}',
  };
}

/// 带业务错误码的异常，用于识别 [_sizeLimitCode]。
class _GuangyaError extends CloudException {
  final int code;
  const _GuangyaError(this.code, super.message);
}

/// 光鸭云盘的 [CloudDrive] 实现（不支持上传），根目录 id 为空串。
class GuangyaDrive extends CloudDrive {
  GuangyaDrive(super.account);

  @override
  String get rootId => '';

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${account.auth['accessToken']}',
    'did': str(account.auth['deviceId']),
    'dt': '4',
    'Accept': 'application/json, text/plain, */*',
    'Origin': _web,
    'Referer': '$_web/',
    'User-Agent': desktopUserAgent,
  };

  Future<Map> _post(String path, Map<String, dynamic> body) async {
    final r = await cloudRequest('POST', '$_api$path', headers: _headers, json: body);
    final m = r.map;
    final code = intOf(m['code']);
    if (r.status == 401 || code == 401) throw const CloudAuthExpired();
    if (!r.ok || code != 0 || m['success'] == false) {
      final msg = str(m['msg'] ?? m['message']);
      throw _GuangyaError(code, msg.isNotEmpty ? msg : 'HTTP ${r.status} code $code');
    }
    return _data(m);
  }

  @override
  Future<void> refreshRaw() async {
    final rt = str(account.auth['refreshToken']);
    if (rt.isEmpty) throw const CloudAuthExpired();
    final r = await cloudRequest(
      'POST',
      '$_account/v1/auth/token',
      headers: {..._accountHeaders(account.auth, withToken: false), 'x-action': '401'},
      json: {'client_id': account.auth['clientId'], 'grant_type': 'refresh_token', 'refresh_token': rt},
    );
    final token = r.ok ? _tokenAuth(r.map, previousRefresh: rt) : null;
    if (token == null) throw CloudAuthExpired(str(r.map['error_description'] ?? r.map['message'] ?? 'HTTP ${r.status}'));
    // 刷新得到的令牌必须属于同一个账号，否则视为登录失效
    final sub = str(_data(r.map)['sub']);
    if (sub.isNotEmpty && sub != str(account.auth['userId'])) throw const CloudAuthExpired();
    account.auth = {...account.auth, ...token};
  }

  /// 判断条目是否是文件夹。resType 1 为文件、2 为文件夹；dirType 对文件和文件夹都可能是 1，
  /// 不能单独作为依据，所以缺 resType 时先看文件名有没有扩展名。
  static bool _isDir(Map e) {
    if (e['isDir'] == true || e['isFolder'] == true) return true;
    final resType = str(e['resType'] ?? e['res_type']);
    if (resType == '1') return false;
    if (resType == '2') return true;
    final name = str(e['name'] ?? e['fileName']);
    if (RegExp(r'\.[A-Za-z0-9]{1,16}$').hasMatch(name)) return false;
    return str(e['dirType'] ?? e['dir_type']) == '1';
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    final seen = <String>{};
    for (var page = 0; ; page++) {
      final d = await _post('/userres/v1/file/get_file_list', {
        'parentId': folderId,
        'page': page,
        'pageSize': 100,
        'orderBy': 0,
        'sortType': 0,
      });
      final list = d['list'] ?? d['items'] ?? d['files'] ?? d['fileList'];
      final rows = list is List ? list : const [];
      var added = 0;
      for (final e in rows) {
        if (e is! Map) continue;
        final id = str(e['fileId'] ?? e['file_id'] ?? e['id'] ?? e['resId']);
        if (id.isEmpty || !seen.add(id)) continue;
        added++;
        out.add(
          CloudFile(
            id: id,
            name: str(e['name'] ?? e['fileName'] ?? e['dirName']),
            isDir: _isDir(e),
            size: intOf(e['size'] ?? e['fileSize']),
          ),
        );
      }
      // 不满一页即最后一页；整页都是重复项说明分页异常，也停止
      if (rows.length < 100 || added == 0) break;
    }
    return out;
  }

  static String _url(Map d) {
    for (final k in const ['signedURL', 'signedUrl', 'url', 'downloadUrl', 'download_url', 'cdnUrl', 'cdn_url']) {
      final v = str(d[k]).trim();
      if (v.startsWith('https://') || v.startsWith('http://')) return v;
    }
    return '';
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    var url = '';
    try {
      url = _url(await _post('/nd.bizuserres.s/v1/get_res_download_url', {'fileId': fileId}));
    } on _GuangyaError catch (e) {
      if (e.code != _sizeLimitCode) rethrow;
      // 大文件改用点播地址，需要先查出文件的 gcid
      final detail = await _post('/userres/v1/file/get_file_detail', {'fileId': fileId});
      final info = detail['fileInfo'] ?? detail['file'] ?? detail['fileDetail'] ?? detail;
      final gcid = str(dig(info, ['gcid']) ?? detail['gcid']);
      if (gcid.isEmpty) rethrow;
      url = _url(await _post('/userres/v1/file/get_vod_download_url', {'fileId': fileId, 'gcid': gcid}));
    }
    if (url.isEmpty) throw const CloudException('no download url');
    return CloudLink(
      url,
      headers: const {'Referer': '$_web/', 'Origin': _web, 'User-Agent': desktopUserAgent},
      expires: DateTime.now().add(const Duration(minutes: 30)),
    );
  }

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  /// 移动、删除可能以后台任务执行：响应带 taskId 时轮询任务状态直到完成。
  /// 状态 2 为成功，-1 / 3 为失败；约 30 秒仍未完成按失败处理。
  Future<void> _waitTask(Map d) async {
    final taskId = str(d['taskId'] ?? d['task_id']).trim();
    if (taskId.isEmpty) return;
    var path = '/nd.bizuserres.s/v1/get_task_status';
    for (var i = 0; i < 60; i++) {
      final Map t;
      try {
        t = await _post(path, {'taskId': taskId});
      } on _GuangyaError catch (e) {
        // 部分环境没有业务网关路径，退回 userres 路径再查一次
        if (path.startsWith('/userres') || !e.message.contains('404')) rethrow;
        path = '/userres/v1/get_task_status';
        continue;
      }
      final status = intOf(t['status']);
      if (status == 2) return;
      if (status == -1 || status == 3) throw CloudException('task failed (status $status)');
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    throw const CloudException('task timeout');
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    await _post('/nd.bizuserres.s/v1/file/rename', {'fileId': fileId, 'newName': newName});
    return fileId;
  }

  @override
  Future<void> deleteRaw(String fileId) async {
    await _waitTask(await _post('/nd.bizuserres.s/v1/file/delete_file', {
      'fileIds': [fileId],
    }));
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    await _waitTask(await _post('/nd.bizuserres.s/v1/file/move_file', {
      'fileIds': [fileId],
      'parentId': folderId,
    }));
    return fileId;
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final d = await _post('/nd.bizuserres.s/v1/file/create_dir', {'dirName': name, 'parentId': parentId, 'failIfNameExist': true});
    final id = str(d['fileId'] ?? d['file_id'] ?? d['id'] ?? dig(d, ['file', 'fileId']));
    if (id.isEmpty) throw const CloudException('no folder id');
    return id;
  }
}
