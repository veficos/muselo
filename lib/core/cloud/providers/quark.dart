import '../drive.dart';
import '../http.dart';
import '../models.dart';

// 夸克网盘。
// 在应用内打开网页版登录并保存 Cookie，不需要开发者密钥。服务端会通过 Set-Cookie 轮换 Cookie，
// 所以每次请求后都要合并保存；Cookie 失效后只能重新登录。
// 上传需要 OSS 分片签名与回调，目前未实现，所以不支持备份。
const _web = 'https://pan.quark.cn';
const _api = 'https://drive-pc.quark.cn/1/clouddrive';
const _query = {'pr': 'ucpro', 'fr': 'pc', 'uc_param_str': ''};

/// 夸克 PC 客户端的 User-Agent。
///
/// 网页版下载地址对大文件有限制，所以取下载地址和播放时都伪装成 PC 客户端，而且两次请求的 UA 必须一致。
const _pcUserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
    'quark-cloud-drive/2.5.56 Chrome/100.0.4896.160 Electron/18.3.5.12-a038f7b798 Safari/537.36 Channel/pckk_other_ch';

/// 夸克网盘的来源描述：网页登录，拿到 `__pus` 以及 `__uid`/`__kps` Cookie 后查询账号信息完成登录。
final quarkProvider = CloudProviderInfo(
  id: 'quark',
  login: WebLogin(
    startUrl: '$_web/',
    userAgent: desktopUserAgent,
    cookieUrls: const ['$_web/', 'https://drive-pc.quark.cn/'],
    check: (state) async {
      final cookies = {...?state.cookies['$_web/'], ...?state.cookies['https://drive-pc.quark.cn/']};
      if (!cookies.containsKey('__pus') || !(cookies.containsKey('__uid') || cookies.containsKey('__kps'))) return null;
      final cookie = cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
      final r = await cloudRequest('GET', '$_web/account/info', query: {'fr': 'pc', 'platform': 'pc'}, headers: _headers(cookie));
      final m = r.map;
      final d = m['data'];
      if (d is! Map) return null;
      final user = d['member'] is Map ? d['member'] as Map : (d['user_info'] is Map ? d['user_info'] as Map : d);
      final name = str(user['nickname'] ?? user['nick_name'] ?? user['nickName'] ?? user['username']);
      final uid = str(user['uid'] ?? user['user_id'] ?? user['member_id'] ?? cookies['__uid']);
      return CloudLoginResult({'cookie': mergeCookieHeader(cookie, r.cookies)}, userId: uid, name: name);
    },
  ),
  create: QuarkDrive.new,
);

Map<String, String> _headers(String cookie, {String userAgent = desktopUserAgent}) => {
  'Cookie': cookie,
  'Accept': 'application/json, text/plain, */*',
  'Origin': _web,
  'Referer': '$_web/',
  'User-Agent': userAgent,
};

/// 夸克网盘的 [CloudDrive] 实现（不支持上传），根目录 id 为 `0`。
class QuarkDrive extends CloudDrive {
  QuarkDrive(super.account);

  @override
  String get rootId => '0';

  String get _cookie => str(account.auth['cookie']);

  /// 调用网盘接口：响应带 Set-Cookie 时立即合并并持久化；业务码 31001 表示登录失效。
  Future<dynamic> _call(String method, String path, {Map<String, String>? query, Object? json, String userAgent = desktopUserAgent}) async {
    final r = await cloudRequest(method, '$_api$path',
        query: {..._query, ...?query}, headers: _headers(_cookie, userAgent: userAgent), json: json);
    if (r.cookies.isNotEmpty) {
      account.auth = {...account.auth, 'cookie': mergeCookieHeader(_cookie, r.cookies)};
      await saveAuth();
    }
    final m = r.map;
    final code = intOf(m['code']);
    if (r.status == 401 || code == 31001) throw const CloudAuthExpired();
    if (code != 0 || m['status'] == 'error' || m.isEmpty) throw CloudException(str(m['message'] ?? 'HTTP ${r.status}'));
    return m;
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    for (var page = 1;; page++) {
      final m = await _call('GET', '/file/sort', query: {
        'pdir_fid': folderId,
        '_page': '$page',
        '_size': '100',
        '_fetch_total': '1',
        // 必须带上这两个参数，否则部分文件（含风险文件名的）不会出现在列表里
        'fetch_all_file': '1',
        'fetch_risk_file_name': '1',
        '_sort': 'file_type:asc,file_name:asc',
      });
      final list = dig(m, ['data', 'list']) as List? ?? const [];
      for (final e in list) {
        if (e is! Map) continue;
        out.add(CloudFile(
          id: str(e['fid']),
          name: str(e['file_name']),
          isDir: e['dir'] == true || intOf(e['file_type']) == 0,
          size: intOf(e['size']),
        ));
      }
      final total = intOf(dig(m, ['metadata', '_total']));
      if (list.isEmpty || page * 100 >= total) break;
    }
    return out;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final m = await _call('POST', '/file/download',
        query: const {'sys': 'win32', 've': '2.5.56', 'ut': '', 'guid': ''},
        userAgent: _pcUserAgent,
        json: {
          'fids': [fileId],
        });
    final url = str(dig(m, ['data', 0, 'download_url']));
    if (url.isEmpty) throw const CloudException('no download url');
    // 下载时必须带账号 Cookie，以及与取地址时相同的 User-Agent
    return CloudLink(url, headers: {'Cookie': _cookie, 'User-Agent': _pcUserAgent, 'Referer': '$_web/', 'Origin': _web},
        expires: DateTime.now().add(const Duration(minutes: 20)));
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final m = await _call('POST', '/file', json: {'pdir_fid': parentId, 'file_name': name, 'dir_init_lock': false, 'dir_path': ''});
    final fid = str(dig(m, ['data', 'fid']));
    if (fid.isEmpty) throw const CloudException('no folder id');
    return fid;
  }

  // ---- 文件管理。删除进回收站；移动、删除是服务端异步任务，提交后短暂轮询任务状态。

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  // 重名由服务端拒绝（返回非 0 业务码），不会覆盖已有文件。
  @override
  Future<String> renameRaw(String fileId, String newName) async {
    await _call('POST', '/file/rename', json: {'fid': fileId, 'file_name': newName});
    return fileId;
  }

  @override
  Future<void> deleteRaw(String fileId) async {
    final m = await _call('POST', '/file/delete', json: {
      'action_type': 1,
      'filelist': [fileId],
      'exclude_fids': const [],
    });
    await _waitTask(str(dig(m, ['data', 'task_id'])));
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    // 接口只给 fid，取不到所在文件夹；目标文件夹里已有这个 fid 就说明无需移动。
    if ((await listRaw(folderId)).any((f) => f.id == fileId)) return fileId;
    final m = await _call('POST', '/file/move', json: {
      'action_type': 1,
      'to_pdir_fid': folderId,
      'filelist': [fileId],
      'exclude_fids': const [],
    });
    await _waitTask(str(dig(m, ['data', 'task_id'])));
    return fileId;
  }

  /// 轮询异步任务直到完成（status 2），最多约 10 秒；查询失败或超时不报错，操作已被受理。
  Future<void> _waitTask(String taskId) async {
    if (taskId.isEmpty) return;
    for (var i = 0; i < 20; i++) {
      try {
        final m = await _call('GET', '/task', query: {'task_id': taskId, 'retry_index': '$i'});
        if (intOf(dig(m, ['data', 'status'])) == 2) return;
      } on CloudAuthExpired {
        rethrow;
      } on CloudException {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }
}
