import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../drive.dart';
import '../http.dart';
import '../models.dart';

/// 中国移动云盘：在应用内打开移动云盘网页版登录，页面脚本截取网页请求文件列表时使用的
/// Authorization 与客户端请求头，之后按相同方式签名调用个人云接口。无需开发者密钥；
/// 网页登录凭据不能刷新，过期后需要重新登录。
const _web = 'https://yun.139.com';

/// 包装 XHR 与 fetch：文件列表请求成功后，把请求地址与请求头上报给应用。
const _captureScript = r'''
(function () {
  if (window.__museloCapture) return;
  window.__museloCapture = true;
  function report(url, headers) {
    try {
      if (!/\/file\/list(\?|$)/.test(url)) return;
      if (!headers['authorization']) return;
      window.flutter_inappwebview.callHandler('muselo', { url: url, headers: headers });
    } catch (e) {}
  }
  var open = XMLHttpRequest.prototype.open;
  var setHeader = XMLHttpRequest.prototype.setRequestHeader;
  var send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (method, url) {
    this.__museloUrl = url;
    this.__museloHeaders = {};
    return open.apply(this, arguments);
  };
  XMLHttpRequest.prototype.setRequestHeader = function (key, value) {
    if (this.__museloHeaders) this.__museloHeaders[String(key).toLowerCase()] = String(value);
    return setHeader.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function () {
    var xhr = this;
    xhr.addEventListener('load', function () {
      if (xhr.status >= 200 && xhr.status < 300) {
        try { report(new URL(xhr.__museloUrl, location.href).href, xhr.__museloHeaders || {}); } catch (e) {}
      }
    });
    return send.apply(this, arguments);
  };
  var origFetch = window.fetch;
  if (origFetch) {
    window.fetch = function (input, init) {
      var url = typeof input === 'string' ? input : (input && input.url) || '';
      var headers = {};
      try {
        var src = (init && init.headers) || (input && input.headers);
        if (src) new Headers(src).forEach(function (v, k) { headers[k.toLowerCase()] = v; });
      } catch (e) {}
      return origFetch.apply(this, arguments).then(function (res) {
        if (res.ok) { try { report(new URL(url, location.href).href, headers); } catch (e) {} }
        return res;
      });
    };
  }
})();
''';

/// 不随请求重放的请求头（由本地重新生成）
const _skipHeaders = {'authorization', 'mcloud-sign', 'content-type', 'content-length', 'cookie', 'host', 'accept-encoding', 'user-agent'};

final cloud139Provider = CloudProviderInfo(
  id: 'cloud139',
  supportsBackup: true,
  login: WebLogin(
    startUrl: '$_web/w/',
    userAgent: desktopUserAgent,
    userScript: _captureScript,
    check: (state) async {
      for (final msg in state.messages.reversed) {
        if (msg is! Map || msg['url'] is! String || msg['headers'] is! Map) continue;
        final url = Uri.parse(msg['url'] as String);
        final path = url.path;
        final base = '${url.scheme}://${url.host}${path.substring(0, path.length - '/file/list'.length)}';
        final headers = {for (final e in (msg['headers'] as Map).entries) '${e.key}'.toLowerCase(): '${e.value}'};
        final authorization = headers['authorization'] ?? '';
        final sign = headers['mcloud-sign'] ?? '';
        final auth = <String, dynamic>{
          'authorization': authorization,
          'base': base,
          'headers': {for (final e in headers.entries) if (!_skipHeaders.contains(e.key)) e.key: e.value},
          // 沿用网页签名里的时间格式（日期时间或毫秒时间戳）
          'dateSign': sign.split(',').first.contains('-'),
        };
        final (account, expires) = parseAuthorization(authorization);
        if (expires > 0) auth['expiresAt'] = expires;
        final drive = Cloud139(CloudAccount(id: '', provider: 'cloud139', name: '', auth: auth));
        await drive.listRaw(drive.rootId);
        return CloudLoginResult(auth, userId: account, name: account);
      }
      return null;
    },
  ),
  create: Cloud139.new,
);

/// 解析 `Basic <base64>`：解码后为 `<前缀>:<账号>:<令牌>`，令牌以 | 分隔，第 4 段是过期时间（毫秒）。
(String, int) parseAuthorization(String authorization) {
  try {
    final raw = utf8.decode(base64.decode(authorization.replaceFirst(RegExp(r'^Basic\s+', caseSensitive: false), '').trim()));
    final parts = raw.split(':');
    final account = parts.length > 1 ? parts[1] : '';
    final token = parts.length > 2 ? parts.sublist(2).join(':').split('|') : const <String>[];
    return (account, token.length > 3 ? int.tryParse(token[3]) ?? 0 : 0);
  } catch (_) {
    return ('', 0);
  }
}

/// mcloud-sign 签名：对请求体做 encodeURIComponent，按字符排序后 Base64，再与时间、随机串一起两次 MD5。
String cloud139Sign(String body, String ts, String rand) {
  final enc = Uri.encodeComponent(body);
  final sorted = (enc.split('')..sort()).join();
  String h(String s) => md5.convert(utf8.encode(s)).toString();
  return h(h(base64.encode(ascii.encode(sorted))) + h('$ts:$rand')).toUpperCase();
}

String _two(int v) => v.toString().padLeft(2, '0');

class Cloud139 extends CloudDrive {
  Cloud139(super.account);

  @override
  String get rootId => '/';

  String get _base => str(account.auth['base']);

  Future<Map<String, dynamic>> _post(String endpoint, Map<String, dynamic> body) async {
    final payload = jsonEncode(body);
    final now = DateTime.now();
    final ts = account.auth['dateSign'] == true
        ? '${now.year}-${_two(now.month)}-${_two(now.day)} ${_two(now.hour)}:${_two(now.minute)}:${_two(now.second)}'
        : '${now.millisecondsSinceEpoch}';
    final rand = randomHex(8);
    final extra = account.auth['headers'];
    final r = await cloudRequest('POST', '$_base$endpoint', json: payload, headers: {
      if (extra is Map) for (final e in extra.entries) '${e.key}': '${e.value}',
      'Authorization': str(account.auth['authorization']),
      'mcloud-sign': '$ts,$rand,${cloud139Sign(payload, ts, rand)}',
      'Accept': 'application/json, text/plain, */*',
      'Origin': _web,
      'Referer': '$_web/w/',
      'User-Agent': desktopUserAgent,
    });
    final m = r.map;
    final code = str(m['code']);
    if (r.status == 401 || code == '9000' || code == '9008' || code == '9100') throw const CloudAuthExpired();
    if (!r.ok || m['success'] == false) throw CloudException(str(m['message'] ?? 'HTTP ${r.status}'));
    return m;
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final out = <CloudFile>[];
    var cursor = '';
    do {
      final m = await _post('/file/list', {
        'imageThumbnailStyleList': ['Small', 'Large'],
        'orderBy': 'updated_at',
        'orderDirection': 'DESC',
        'pageInfo': {'pageCursor': cursor, 'pageSize': 100},
        'parentFileId': folderId,
      });
      final d = m['data'];
      for (final e in (dig(d, ['items']) as List? ?? const [])) {
        if (e is! Map) continue;
        out.add(CloudFile(
          id: str(e['fileId']),
          name: str(e['name']),
          isDir: e['type'] == 'folder',
          size: intOf(e['size']),
        ));
      }
      cursor = str(dig(d, ['nextPageCursor']) ?? dig(d, ['pageInfo', 'nextPageCursor']));
    } while (cursor.isNotEmpty);
    return out;
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final d = (await _post('/file/getDownloadUrl', {'fileId': fileId}))['data'];
    final url = [dig(d, ['cdnUrl']), dig(d, ['url']), dig(d, ['downloadUrl'])].map(str).firstWhere((u) => u.isNotEmpty, orElse: () => '');
    if (url.isEmpty) throw const CloudException('no download url');
    return CloudLink(url,
        headers: const {'User-Agent': desktopUserAgent, 'Referer': '$_web/', 'Origin': _web},
        expires: DateTime.now().add(const Duration(minutes: 10)));
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final d = (await _post('/file/create', {
      'parentFileId': parentId,
      'name': name,
      'description': '',
      'type': 'folder',
      'fileRenameMode': 'force_rename',
    }))['data'];
    return str(dig(d, ['fileId']));
  }

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    // 没有确认可用的覆盖模式：先把同名文件移到回收站
    if (existing != null) {
      await _post('/recyclebin/batchTrash', {
        'fileIds': [existing.id],
      });
    }
    final hash = sha256.convert(bytes).toString();
    final d = (await _post('/file/create', {
      'contentHash': hash,
      'contentHashAlgorithm': 'SHA256',
      'contentType': 'application/octet-stream',
      'parallelUpload': false,
      'partInfos': [
        {'partNumber': 1, 'partSize': bytes.length, 'parallelHashCtx': {'partOffset': 0}},
      ],
      'size': bytes.length,
      'parentFileId': parentId,
      'name': name,
      'type': 'file',
      'fileRenameMode': 'auto_rename',
    }))['data'];
    final parts = dig(d, ['partInfos']);
    if (dig(d, ['exist']) == true || (dig(d, ['rapidUpload']) == true && (parts is! List || parts.isEmpty))) return;
    final url = parts is List && parts.isNotEmpty ? str(dig(parts.first, ['uploadUrl'])) : '';
    if (url.isEmpty) throw const CloudException('no upload url');
    final put = await cloudRequest('PUT', url,
        bytes: bytes, contentType: 'application/octet-stream', headers: const {'Origin': _web, 'Referer': '$_web/'});
    if (!put.ok) throw CloudException('upload HTTP ${put.status}');
    await _post('/file/complete', {
      'contentHash': hash,
      'contentHashAlgorithm': 'SHA256',
      'fileId': dig(d, ['fileId']),
      'uploadId': dig(d, ['uploadId']),
    });
  }
}
