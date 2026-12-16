import '../drive.dart';
import '../http.dart';
import '../models.dart';

/// 天翼云盘：在应用内打开天翼云盘网页版登录，保存登录 Cookie，按网页版接口浏览与下载。
/// 无需开发者密钥；Cookie 失效后需要重新登录。上传需要加密参数与签名，暂不支持备份。
const _web = 'https://cloud.189.cn';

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

class Cloud189 extends CloudDrive {
  Cloud189(super.account);

  @override
  String get rootId => '-11';

  String get _cookie => str(account.auth['cookie']);

  Future<Map<String, dynamic>> _get(String path, Map<String, String> query) async {
    final r = await cloudRequest('GET', '$_web$path', headers: _headers(_cookie), query: {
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

  /// 网页会话失效时用 Cookie 重新取一次 sessionKey；Cookie 也失效时需要重新登录。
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
  Future<CloudLink> linkRaw(String fileId) async {
    final m = await _get('/api/open/file/getFileDownloadUrl.action', {'fileId': fileId});
    var url = str(m['fileDownloadUrl'] ?? m['downloadUrl'] ?? m['url']).replaceAll('&amp;', '&');
    if (url.isEmpty) throw const CloudException('no download url');
    if (url.startsWith('http://')) url = 'https://${url.substring(7)}';
    return CloudLink(url,
        headers: const {'User-Agent': desktopUserAgent, 'Referer': _web}, expires: DateTime.now().add(const Duration(minutes: 10)));
  }
}
