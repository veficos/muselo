import '../drive.dart';
import '../http.dart';
import '../models.dart';

// 天翼云盘。
// 在应用内打开网页版登录并保存 Cookie，之后按网页版接口浏览和下载。不需要开发者密钥，Cookie 失效后
// 只能重新登录。网页版上传需要加密参数与签名，目前未实现，所以不支持备份。
// 删除、移动走网页版的异步批量任务（需文件名并轮询任务、处理冲突状态），未经实测，暂不支持；只支持改名。
const _web = 'https://cloud.189.cn';

/// 天翼云盘的来源描述：网页登录，出现 `COOKIE_LOGIN_USER` 后用 Cookie 换取 sessionKey 即视为登录完成。
final cloud189Provider = CloudProviderInfo(
  id: 'cloud189',
  login: WebLogin(
    startUrl: '$_web/web/login.html',
    userAgent: desktopUserAgent,
    cookieUrls: const ['$_web/'],
    check: (state) async {
      final cookies = state.cookies['$_web/'] ?? const {};
      if (!cookies.containsKey('COOKIE_LOGIN_USER')) return null;
      final cookie = state.cookieHeader('$_web/');
      final r = await cloudRequest('GET', '$_web/api/portal/v2/getUserBriefInfo.action', headers: _headers(cookie));
      final m = r.map;
      final sessionKey = str(m['sessionKey']);
      if (sessionKey.isEmpty) return null;
      final account = str(m['userAccount'] ?? m['loginName']);
      final name = str(m['nickname']).isNotEmpty ? str(m['nickname']) : account;
      return CloudLoginResult({'cookie': mergeCookieHeader(cookie, r.cookies), 'sessionKey': sessionKey},
          userId: str(m['userId']).isNotEmpty ? str(m['userId']) : account, name: name);
    },
  ),
  create: Cloud189.new,
);

Map<String, String> _headers(String cookie) => {
  'Cookie': cookie,
  'Accept': 'application/json;charset=UTF-8',
  'Referer': '$_web/web/main/',
  'User-Agent': desktopUserAgent,
};

/// 天翼云盘的 [CloudDrive] 实现。根目录 id 为 `-11`，只支持浏览、下载和改名。
class Cloud189 extends CloudDrive {
  Cloud189(super.account);

  @override
  String get rootId => '-11';

  String get _cookie => str(account.auth['cookie']);

  /// 带 sessionKey 的 GET；`noCache` 用于绕过缓存。会话失效（InvalidSessionKey 等）抛 [CloudAuthExpired]。
  Future<Map<String, dynamic>> _get(String path, Map<String, String> query) => _send('GET', path, query: query);

  /// 带 sessionKey 的表单 POST，错误处理同 [_get]。
  Future<Map<String, dynamic>> _post(String path, Map<String, String> form) => _send('POST', path, form: form);

  Future<Map<String, dynamic>> _send(String method, String path, {Map<String, String> query = const {}, Map<String, String>? form}) async {
    final r = await cloudRequest(method, '$_web$path', headers: _headers(_cookie), form: form, query: {
      ...query,
      'sessionKey': str(account.auth['sessionKey']),
      'noCache': '${DateTime.now().microsecondsSinceEpoch}',
    });
    final m = r.map;
    final code = str(m['res_code'] ?? m['errorCode']);
    final msg = str(m['res_message'] ?? m['errorMsg']);
    if (r.status == 401 || code == 'InvalidSessionKey' || msg.contains('userSessionBO is null')) throw const CloudAuthExpired();
    if (m.isEmpty || (code.isNotEmpty && code != '0')) throw CloudException(msg.isNotEmpty ? msg : 'HTTP ${r.status}');
    return m;
  }

  /// sessionKey 失效时用 Cookie 重新换一个；Cookie 也失效则抛 [CloudAuthExpired]，需要重新登录。
  @override
  Future<void> refreshRaw() async {
    final r = await cloudRequest('GET', '$_web/api/portal/v2/getUserBriefInfo.action', headers: _headers(_cookie));
    final sessionKey = str(r.map['sessionKey']);
    if (sessionKey.isEmpty) throw const CloudAuthExpired();
    account.auth = {...account.auth, 'sessionKey': sessionKey, 'cookie': mergeCookieHeader(_cookie, r.cookies)};
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    for (var page = 1;; page++) {
      final m = await _get('/api/open/file/listFiles.action', {
        'folderId': folderId,
        'pageNum': '$page',
        'pageSize': '200',
        'mediaType': '0',
        'iconOption': '5',
        'orderBy': 'filename',
        'descending': 'false',
      });
      final ao = m['fileListAO'] ?? dig(m, ['data', 'fileListAO']);
      final folders = dig(ao, ['folderList']) as List? ?? const [];
      final files = dig(ao, ['fileList']) as List? ?? const [];
      for (final e in folders) {
        if (e is Map) out.add(CloudFile(id: str(e['id']), name: str(e['name']), isDir: true));
      }
      for (final e in files) {
        if (e is! Map) continue;
        out.add(CloudFile(id: str(e['id']), name: str(e['name']), isDir: false, size: intOf(e['size'])));
      }
      final count = intOf(dig(ao, ['count']));
      if (folders.length + files.length < 200 || (count > 0 && page * 200 >= count)) break;
    }
    return out;
  }

  @override
  bool get canRename => true;

  /// 文件改名，fileId 不变。
  @override
  Future<String> renameRaw(String fileId, String newName) async {
    await _post('/api/open/file/renameFile.action', {'fileId': fileId, 'destFileName': newName});
    return fileId;
  }

  /// 文件夹改名走单独的接口，folderId 不变。
  @override
  Future<String> renameFolderRaw(String folderId, String newName) async {
    await _post('/api/open/file/renameFolder.action', {'folderId': folderId, 'destFolderName': newName});
    return folderId;
  }

  @override
  bool get canCreateFolder => true;

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final m = await _post('/api/open/file/createFolder.action', {'parentFolderId': parentId, 'folderName': name});
    final id = str(m['id'] ?? dig(m, ['folder', 'id']));
    if (id.isEmpty) throw const CloudException('no folder id');
    return id;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final m = await _get('/api/open/file/getFileDownloadUrl.action', {'fileId': fileId});
    var url = str(m['fileDownloadUrl'] ?? m['downloadUrl'] ?? m['url']).replaceAll('&amp;', '&');
    if (url.isEmpty) throw const CloudException('no download url');
    // 接口可能给 http 地址，统一升级为 https
    if (url.startsWith('http://')) url = 'https://${url.substring(7)}';
    return CloudLink(url,
        headers: const {'User-Agent': desktopUserAgent, 'Referer': _web}, expires: DateTime.now().add(const Duration(minutes: 10)));
  }
}
