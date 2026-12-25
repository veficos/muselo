import 'dart:async';
import 'dart:io' show Platform;

import '../../../config/global_data.dart' show appVersionName;
import '../../../lang/i18n.dart';
import '../accounts.dart';
import '../drive.dart';
import '../http.dart';
import '../models.dart';

// Plex 媒体服务器。
// - 授权：plex.tv 的 PIN 流程（扫二维码或在本机浏览器打开授权页）拿到账号令牌，再从 plex.tv 资源列表
//   找出账号下的媒体服务器，按「局域网 › 远程 › 中继」顺序选第一个能连通的地址。
// - 访问：使用服务器自己的访问令牌，只放在 `X-Plex-Token` 请求头里，不进地址；当前地址连不上时
//   从保存的候选地址中重新选择。
// - 令牌失效（HTTP 401）无法静默续期，只能重新授权。凭据只存本机。
//
// 虚拟文件 id 约定：
// - 文件夹：`''`（根）、`section:<库>`、`artists:<库>`、`albums:<库>`、`artist:<艺人>`、`album:<专辑>`、
//   `playlists`、`playlist:<列表>`
// - 歌曲：文件分段路径（`/library/parts/...`）；封面：`cover:<thumb 路径>`

const _url = 'url';
const _token = 'token';
const _clientId = 'clientId';
const _machineId = 'machineId';
const _connections = 'connections';

const _plexTv = 'https://plex.tv/api/v2';
// 分页大小，以及单个虚拟文件夹最多列出的条目数
const _pageSize = 500;
const _maxItems = 5000;

/// Plex 客户端标识请求头；传入 [token] 时附带 `X-Plex-Token`。
Map<String, String> plexHeaders(String clientId, [String token = '']) => {
  'Accept': 'application/json',
  'X-Plex-Product': 'Muselo',
  'X-Plex-Version': appVersionName,
  'X-Plex-Client-Identifier': clientId,
  'X-Plex-Platform': Platform.isIOS ? 'iOS' : (Platform.isAndroid ? 'Android' : Platform.operatingSystem),
  'X-Plex-Device-Name': 'Muselo',
  if (token.isNotEmpty) 'X-Plex-Token': token,
};

/// 把资源列表里的 connections 转成按「局域网、远程、中继」排序的地址列表（去掉末尾 `/`）。
List<String> plexConnectionOrder(List connections) {
  int rank(Map c) => c['relay'] == true ? 2 : (c['local'] == true ? 0 : 1);
  final list = connections.whereType<Map>().where((c) => str(c['uri']).isNotEmpty).toList()
    ..sort((a, b) => rank(a).compareTo(rank(b)));
  return [for (final c in list) str(c['uri']).replaceAll(RegExp(r'/+$'), '')];
}

/// 依次请求各地址的 `/identity`（每个 6 秒超时），返回第一个能访问的；全部失败抛 [CloudException]。
Future<String> _pickConnection(List<String> uris, String clientId, String token) async {
  for (final uri in uris) {
    try {
      final r = await cloudRequest('GET', '$uri/identity', headers: plexHeaders(clientId, token), timeout: const Duration(seconds: 6));
      if (r.ok) return uri;
    } on CloudException {
      // 连不上就试下一个地址
    }
  }
  throw const CloudException('Plex: server unreachable');
}

/// 一次 PIN 授权会话。每次登录生成新的 client id；二维码内容同时作为可直接打开的授权页链接。
class _PlexPin extends QrSession {
  _PlexPin(this._clientId, this._id, this._code);
  final String _clientId;
  final int _id;
  final String _code;

  static Future<QrSession> start() async {
    final clientId = randomHex(16);
    final r = await cloudRequest('POST', '$_plexTv/pins', query: {'strong': 'true'}, headers: plexHeaders(clientId));
    if (!r.ok) throw CloudException('Plex: HTTP ${r.status}');
    final m = r.map;
    final id = intOf(m['id']), code = str(m['code']);
    if (id == 0 || code.isEmpty) throw const CloudException('Plex: unexpected response');
    return _PlexPin(clientId, id, code);
  }

  @override
  String get content =>
      'https://app.plex.tv/auth#?${Uri(queryParameters: {'clientID': _clientId, 'code': _code, 'context[device][product]': 'Muselo'}).query}';

  @override
  String? get appLink => content;

  @override
  Future<(QrState, CloudLoginResult?)> poll() async {
    final r = await cloudRequest('GET', '$_plexTv/pins/$_id', query: {'code': _code}, headers: plexHeaders(_clientId));
    if (r.status == 404) return (QrState.expired, null);
    if (!r.ok) return (QrState.waiting, null);
    final m = r.map;
    final token = str(m['authToken']);
    if (token.isEmpty) return (intOf(m['expiresIn']) <= 0 && m['expiresIn'] != null ? QrState.expired : QrState.waiting, null);
    return (QrState.done, await _finish(_clientId, token));
  }
}

/// 用账号令牌找到可用的媒体服务器，返回保存的凭据（地址、服务器令牌、候选地址等）。
Future<CloudLoginResult> _finish(String clientId, String accountToken) async {
  final user = await cloudRequest('GET', '$_plexTv/user', headers: plexHeaders(clientId, accountToken));
  if (user.status == 401) throw const CloudAuthExpired();
  if (!user.ok) throw CloudException('Plex: HTTP ${user.status}');
  final userId = str(user.map['id']);
  final res = await cloudRequest('GET', '$_plexTv/resources', query: {'includeHttps': '1', 'includeRelay': '1'}, headers: plexHeaders(clientId, accountToken));
  if (!res.ok) throw CloudException('Plex: HTTP ${res.status}');
  final servers = [
    for (final s in (res.json is List ? res.json as List : const []).whereType<Map>())
      if (str(s['provides']).split(',').contains('server') && str(s['accessToken']).isNotEmpty && s['connections'] is List) s,
  ]..sort((a, b) => (b['owned'] == true ? 1 : 0).compareTo(a['owned'] == true ? 1 : 0));
  if (servers.isEmpty) throw CloudException(i18n.t('media_plex_no_server'));
  // 账号下有多台服务器时取第一台能连通的；上面已把自己拥有的服务器排在前面
  Object? lastError;
  for (final s in servers) {
    final token = str(s['accessToken']);
    final uris = plexConnectionOrder(s['connections'] as List);
    try {
      final url = await _pickConnection(uris, clientId, token);
      final machineId = str(s['clientIdentifier']);
      return CloudLoginResult(
        {_url: url, _token: token, _clientId: clientId, _machineId: machineId, _connections: uris},
        userId: '$userId@$machineId',
        name: str(s['name']).isEmpty ? 'Plex' : str(s['name']),
      );
    } on CloudException catch (e) {
      lastError = e;
    }
  }
  throw lastError ?? const CloudException('Plex: server unreachable');
}

/// Plex 的来源描述：PIN 授权登录。
final plexProvider = CloudProviderInfo(
  id: 'plex',
  network: true,
  media: true,
  login: const QrLogin(_PlexPin.start),
  create: PlexDrive.new,
);

/// 把一条 track 条目 JSON 转成带 [CloudTrack] 元数据的歌曲文件。
///
/// 文件 id 用第一个 Part 的路径；格式优先取 Part/Media 的 container，都没有时从路径扩展名推断，缺省 mp3。
/// 封面依次取曲目、专辑、艺人的 thumb。
CloudFile plexTrackFile(Map item) {
  final media = item['Media'];
  final m0 = media is List && media.isNotEmpty && media.first is Map ? media.first as Map : const {};
  final parts = m0['Part'];
  final part = parts is List && parts.isNotEmpty && parts.first is Map ? parts.first as Map : const {};
  final key = str(part['key']);
  final title = str(item['title']);
  var container = str(part['container']).isNotEmpty ? str(part['container']) : str(m0['container']);
  if (container.isEmpty) {
    final dot = key.lastIndexOf('.');
    container = dot > 0 && dot > key.lastIndexOf('/') ? key.substring(dot + 1) : 'mp3';
  }
  final thumb = [item['thumb'], item['parentThumb'], item['grandparentThumb']].map(str).firstWhere((t) => t.isNotEmpty, orElse: () => '');
  final artist = str(item['originalTitle']).isNotEmpty ? str(item['originalTitle']) : str(item['grandparentTitle']);
  final name = title.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  return CloudFile(
    id: key,
    name: '${name.isEmpty ? str(item['ratingKey']) : name}.${container.toLowerCase()}',
    isDir: false,
    size: intOf(part['size']),
    track: CloudTrack(
      title: title,
      artist: artist,
      album: str(item['parentTitle']),
      duration: intOf(item['duration']) ~/ 1000,
      coverId: thumb.isEmpty ? null : 'cover:$thumb',
    ),
  );
}

/// Plex 的只读 [CloudDrive] 实现，把媒体库映射成虚拟文件夹树（id 约定见文件开头）。
class PlexDrive extends CloudDrive {
  PlexDrive(super.account);

  String get _base => str(account.auth[_url]);
  Map<String, String> get _headers => plexHeaders(str(account.auth[_clientId]), str(account.auth[_token]));

  @override
  String get rootId => '';

  Future<void>? _reconnecting;

  /// 当前地址连不上时从候选地址中重新选择并持久化。并发调用共享同一次重选。
  Future<void> _reconnect() => _reconnecting ??= () async {
    final list = account.auth[_connections];
    final uris = list is List ? list.map(str).where((u) => u.isNotEmpty).toList() : <String>[];
    final url = await _pickConnection(uris, str(account.auth[_clientId]), str(account.auth[_token]));
    if (url != _base) {
      account.auth = {...account.auth, _url: url};
      await saveCloudAccount(account);
    }
  }().whenComplete(() {
    _reconnecting = null;
  });

  /// GET 并返回 MediaContainer；网络异常时先重选地址再重试一次。
  Future<Map> _get(String path, [Map<String, String>? query]) async {
    CloudResponse r;
    try {
      r = await cloudRequest('GET', '$_base$path', query: query, headers: _headers, timeout: const Duration(seconds: 20));
    } on CloudException {
      await _reconnect();
      r = await cloudRequest('GET', '$_base$path', query: query, headers: _headers, timeout: const Duration(seconds: 20));
    }
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException('Plex: HTTP ${r.status}');
    final c = r.map['MediaContainer'];
    return c is Map ? c : const {};
  }

  /// 分页取出 MediaContainer 里的 [field]（Metadata 或 Directory），最多 [_maxItems] 条。
  Future<List<Map>> _items(String path, {Map<String, String> query = const {}, String field = 'Metadata'}) async {
    final out = <Map>[];
    var start = 0;
    while (out.length < _maxItems) {
      final c = await _get(path, {...query, 'X-Plex-Container-Start': '$start', 'X-Plex-Container-Size': '$_pageSize'});
      final items = c[field];
      if (items is! List || items.isEmpty) break;
      out.addAll(items.whereType<Map>());
      start += items.length;
      final total = intOf(c['totalSize']);
      if (total == 0 || start >= total) break;
    }
    return out;
  }

  /// Plex 令牌无法静默续期，失效后只能重新授权。
  @override
  Future<void> refreshRaw() async => throw const CloudAuthExpired();

  CloudFile _dir(String id, String name) => CloudFile(id: id, name: name, isDir: true);

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final i = folderId.indexOf(':');
    final kind = i < 0 ? folderId : folderId.substring(0, i);
    final arg = i < 0 ? '' : Uri.encodeComponent(folderId.substring(i + 1));
    // type 8 为艺人、9 为专辑
    switch (kind) {
      case '':
        final c = await _get('/library/sections');
        final dirs = c['Directory'] is List ? (c['Directory'] as List).whereType<Map>() : const <Map>[];
        return [
          for (final d in dirs)
            if (str(d['type']) == 'artist') _dir('section:${str(d['key'])}', str(d['title'])),
          _dir('playlists', i18n.t('media_playlists')),
        ];
      case 'section':
        return [_dir('artists:${folderId.substring(i + 1)}', i18n.t('media_artists')), _dir('albums:${folderId.substring(i + 1)}', i18n.t('media_albums'))];
      case 'artists':
        final items = await _items('/library/sections/$arg/all', query: {'type': '8', 'sort': 'titleSort'});
        return [for (final a in items) _dir('artist:${str(a['ratingKey'])}', str(a['title']))];
      case 'albums':
        final items = await _items('/library/sections/$arg/all', query: {'type': '9', 'sort': 'titleSort'});
        return [for (final a in items) _dir('album:${str(a['ratingKey'])}', str(a['title']))];
      case 'artist':
        final items = await _items('/library/metadata/$arg/children');
        return [
          for (final a in items)
            if (str(a['type']) == 'album') _dir('album:${str(a['ratingKey'])}', str(a['title'])),
        ];
      case 'album':
        final items = await _items('/library/metadata/$arg/children');
        return [
          for (final t in items)
            if (str(t['type']) == 'track') plexTrackFile(t),
        ];
      case 'playlists':
        final items = await _items('/playlists', query: {'playlistType': 'audio'});
        return [for (final p in items) _dir('playlist:${str(p['ratingKey'])}', str(p['title']))];
      case 'playlist':
        final items = await _items('/playlists/$arg/items');
        return [
          for (final t in items)
            if (str(t['type']) == 'track') plexTrackFile(t),
        ];
    }
    throw const CloudException('folder not found');
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final String path;
    if (fileId.startsWith('cover:')) {
      path = Uri(path: '/photo/:/transcode', queryParameters: {
        'width': '500',
        'height': '500',
        'minSize': '1',
        'upscale': '1',
        'url': fileId.substring(6),
      }).toString();
    } else if (fileId.startsWith('/library/')) {
      // 播放前先确认服务器可达，当前地址连不上时借 [_get] 换到其他候选地址
      await _get('/identity');
      path = fileId;
    } else {
      throw const CloudException('file not found');
    }
    return CloudLink('$_base$path', headers: _headers, expires: DateTime.now().add(const Duration(days: 1)));
  }
}
