import 'dart:convert';
import 'dart:io' show Platform;

import '../../../config/global_data.dart' show appVersionName;
import '../../../lang/i18n.dart';
import '../drive.dart';
import '../http.dart';
import '../models.dart';

// Emby / Jellyfin 媒体服务器（两者 API 同源，共用一份实现）。
// - 登录：用户名密码换访问令牌；令牌失效（HTTP 401）时用本机保存的用户名密码自动重新登录。
// - 浏览：音乐库 › 艺人/专辑 › 歌曲，以及播放列表。
// - 播放：`Audio/{id}/stream?static=true` 取原始文件；封面、歌词同样经本机中转读取。
//   令牌只放在请求头里，绝不拼进地址。
//
// 虚拟文件 id 约定：
// - 文件夹：`''`（根）、`view:<库>`、`artists:<库>`、`albums:<库>`、`artist:<艺人>`、`album:<专辑>`、
//   `playlists`、`playlist:<列表>`
// - 歌曲：服务器条目 id；封面：`cover:<条目>:<图片 tag>`；歌词（仅 Jellyfin）：`lyrics:<条目>`

const _url = 'url';
const _user = 'username';
const _pass = 'password';
const _token = 'token';
const _userId = 'userId';
const _deviceId = 'deviceId';

// 分页大小，以及单个虚拟文件夹最多列出的条目数
const _pageSize = 500;
const _maxItems = 5000;

const _audioFields = 'MediaSources,Container,Artists,AlbumArtist,Album,AlbumId,AlbumPrimaryImageTag,RunTimeTicks,ImageTags';

/// 规范化用户输入的服务器地址：缺协议时补 `http://`，去掉末尾 `/`，保留 `/emby`、`/jellyfin` 等路径前缀。
///
/// 非 http(s)、没有主机或带 userinfo 的地址抛 [CloudException]。
Uri parseMediaServerBase(String input) {
  var s = input.trim();
  if (!s.contains('://')) s = 'http://$s';
  final u = Uri.tryParse(s);
  if (u == null || (u.scheme != 'http' && u.scheme != 'https') || u.host.isEmpty || u.userInfo.isNotEmpty) {
    throw const CloudException('invalid address');
  }
  return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null, path: u.path.replaceAll(RegExp(r'/+$'), ''));
}

String _device() => Platform.isIOS ? 'iOS' : (Platform.isAndroid ? 'Android' : Platform.operatingSystem);

/// `MediaBrowser ...` 客户端描述串；Jellyfin 的 Authorization 与 Emby 的 X-Emby-Authorization 格式相同。
String _clientInfo(String deviceId, [String token = '']) =>
    'MediaBrowser Client="Muselo", Device="${_device()}", DeviceId="$deviceId", Version="$appVersionName"${token.isEmpty ? '' : ', Token="$token"'}';

/// 生成请求头。Jellyfin 把令牌写进 Authorization 的 Token 字段；Emby 用单独的 X-Emby-Token 头。
Map<String, String> mediaServerHeaders({required bool jellyfin, required String deviceId, String token = ''}) => jellyfin
    ? {'Authorization': _clientInfo(deviceId, token), 'Accept': 'application/json'}
    : {
        'X-Emby-Authorization': _clientInfo(deviceId),
        if (token.isNotEmpty) 'X-Emby-Token': token,
        'Accept': 'application/json',
      };

/// 把 RunTimeTicks（单位 100 纳秒）换算成整秒。
int ticksToSeconds(dynamic ticks) => intOf(ticks) ~/ 10000000;

/// 把 Jellyfin 歌词接口的 JSON 转成 LRC 文本（`[mm:ss.cc]`）；没有时间戳的行原样输出。
String jellyfinLyricsToLrc(dynamic data) {
  final lines = data is Map ? data['Lyrics'] : null;
  if (lines is! List) return '';
  final out = StringBuffer();
  for (final l in lines) {
    if (l is! Map) continue;
    final text = str(l['Text']);
    final start = l['Start'];
    if (start == null) {
      out.writeln(text);
      continue;
    }
    final ms = intOf(start) ~/ 10000;
    final m = ms ~/ 60000, s = (ms % 60000) ~/ 1000, cs = (ms % 1000) ~/ 10;
    out.writeln('[${'$m'.padLeft(2, '0')}:${'$s'.padLeft(2, '0')}.${'$cs'.padLeft(2, '0')}]$text');
  }
  return out.toString();
}

/// 把文件名中的非法字符（路径分隔符、通配符、控制字符等）替换为 `_`。
String safeFileName(String name) => name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();

/// 把一条 Audio 条目 JSON 转成带 [CloudTrack] 元数据的歌曲文件。
///
/// 文件名取标题加容器格式后缀（缺省 mp3）；封面优先用歌曲自己的图片，其次用专辑图；
/// 只有 Jellyfin 且条目声明有歌词时才给出 `lyrics:` id。
CloudFile embyTrackFile(Map item, {required bool jellyfin}) {
  final id = str(item['Id']);
  final title = str(item['Name']);
  final artists = item['Artists'];
  var artist = artists is List ? artists.map(str).where((a) => a.isNotEmpty).join('、') : '';
  if (artist.isEmpty) artist = str(item['AlbumArtist']);
  final sources = item['MediaSources'];
  final source = sources is List && sources.isNotEmpty && sources.first is Map ? sources.first as Map : const {};
  var container = str(item['Container']).isNotEmpty ? str(item['Container']) : str(source['Container']);
  container = container.split(',').first.trim().toLowerCase();
  if (container.isEmpty) container = 'mp3';
  final tags = item['ImageTags'];
  final ownTag = tags is Map ? str(tags['Primary']) : '';
  String? cover;
  if (ownTag.isNotEmpty) {
    cover = 'cover:$id:$ownTag';
  } else if (str(item['AlbumId']).isNotEmpty && str(item['AlbumPrimaryImageTag']).isNotEmpty) {
    cover = 'cover:${str(item['AlbumId'])}:${str(item['AlbumPrimaryImageTag'])}';
  }
  final name = safeFileName(title.isEmpty ? id : title);
  return CloudFile(
    id: id,
    name: '${name.isEmpty ? id : name}.$container',
    isDir: false,
    size: intOf(source['Size']),
    track: CloudTrack(
      title: title.isEmpty ? id : title,
      artist: artist,
      album: str(item['Album']),
      duration: ticksToSeconds(item['RunTimeTicks'] ?? source['RunTimeTicks']),
      coverId: cover,
      lyricsId: jellyfin && item['HasLyrics'] == true ? 'lyrics:$id' : null,
    ),
  );
}

/// Emby 与 Jellyfin 共用的来源描述：服务器地址 + 用户名 + 密码登录。
CloudProviderInfo _provider(String id, {required bool jellyfin}) => CloudProviderInfo(
  id: id,
  network: true,
  media: true,
  login: ServerLogin(
    fields: [
      ServerField(_url, 'network_field_url', hint: jellyfin ? 'media_hint_jellyfin' : 'media_hint_emby', required: true),
      const ServerField(_user, 'network_field_username', required: true),
      const ServerField(_pass, 'network_field_password', secure: true),
    ],
    login: (v) => _signIn(id, jellyfin, parseMediaServerBase(v[_url] ?? ''), (v[_user] ?? '').trim(), v[_pass] ?? '', randomHex(16)),
  ),
  create: (account) => EmbyDrive(account, jellyfin: jellyfin),
);

final embyProvider = _provider('emby', jellyfin: false);
final jellyfinProvider = _provider('jellyfin', jellyfin: true);

/// 用户名密码登录，返回保存在本机的凭据（含地址、用户名、密码、令牌、用户 id、设备 id）。
Future<CloudLoginResult> _signIn(String provider, bool jellyfin, Uri base, String user, String pass, String deviceId) async {
  Future<CloudResponse> auth(Uri b) => cloudRequest(
    'POST',
    '$b/Users/AuthenticateByName',
    headers: mediaServerHeaders(jellyfin: jellyfin, deviceId: deviceId),
    json: {'Username': user, 'Pw': pass},
  );
  var r = await auth(base);
  // Emby 常部署在 /emby 路径下：根路径返回 404 时补上 /emby 重试一次
  if (!jellyfin && r.status == 404 && !base.path.endsWith('/emby')) {
    final alt = base.replace(path: '${base.path}/emby');
    final r2 = await auth(alt);
    if (r2.status != 404) {
      r = r2;
      base = alt;
    }
  }
  if (r.status == 401 || r.status == 403) throw const CloudAuthExpired('media server: login failed');
  if (!r.ok) throw CloudException('${jellyfin ? 'Jellyfin' : 'Emby'}: HTTP ${r.status}');
  final m = r.map;
  final token = str(m['AccessToken']);
  final userId = str(dig(m, ['User', 'Id']));
  if (token.isEmpty || userId.isEmpty) throw CloudException('${jellyfin ? 'Jellyfin' : 'Emby'}: unexpected response');
  final serverName = str(dig(m, ['User', 'ServerName']));
  final host = '${base.host}${base.hasPort ? ':${base.port}' : ''}';
  return CloudLoginResult(
    {_url: base.toString(), _user: user, _pass: pass, _token: token, _userId: userId, _deviceId: deviceId},
    userId: '$userId@${str(m['ServerId']).isNotEmpty ? str(m['ServerId']) : base}',
    name: serverName.isNotEmpty ? '$serverName · $user' : '$host · $user',
  );
}

/// Emby/Jellyfin 的只读 [CloudDrive] 实现，把媒体库映射成虚拟文件夹树（id 约定见文件开头）。
class EmbyDrive extends CloudDrive {
  EmbyDrive(super.account, {required this.jellyfin});
  final bool jellyfin;

  String get _base => parseMediaServerBase('${account.auth[_url]}').toString();
  String get _uid => str(account.auth[_userId]);
  // 旧账号可能没存 deviceId，退回用账号 id
  String get _deviceIdValue {
    final d = str(account.auth[_deviceId]);
    return d.isEmpty ? account.id : d;
  }

  Map<String, String> get _headers => mediaServerHeaders(jellyfin: jellyfin, deviceId: _deviceIdValue, token: str(account.auth[_token]));

  @override
  String get rootId => '';

  Future<dynamic> _get(String path, [Map<String, String>? query]) async {
    final r = await cloudRequest('GET', '$_base/$path', query: query, headers: _headers);
    if (r.status == 401) throw const CloudAuthExpired();
    if (!r.ok) throw CloudException('${jellyfin ? 'Jellyfin' : 'Emby'}: HTTP ${r.status}');
    return r.json;
  }

  /// 分页取出全部条目，最多 [_maxItems] 条。
  Future<List<Map>> _items(String path, Map<String, String> query) async {
    final out = <Map>[];
    var start = 0;
    while (out.length < _maxItems) {
      final data = await _get(path, {...query, 'StartIndex': '$start', 'Limit': '$_pageSize'});
      final items = data is Map ? data['Items'] : null;
      if (items is! List || items.isEmpty) break;
      out.addAll(items.whereType<Map>());
      start += items.length;
      final total = data is Map ? intOf(data['TotalRecordCount']) : 0;
      if (start >= total) break;
    }
    return out;
  }

  /// 用保存的用户名密码重新登录以换取新令牌；没有用户名时只能让用户重新登录。
  @override
  Future<void> refreshRaw() async {
    final user = str(account.auth[_user]);
    if (user.isEmpty) throw const CloudAuthExpired();
    final r = await _signIn(account.provider, jellyfin, parseMediaServerBase('${account.auth[_url]}'), user, str(account.auth[_pass]), _deviceIdValue);
    account.auth = {...account.auth, ...r.auth};
  }

  CloudFile _dir(String id, String name) => CloudFile(id: id, name: name, isDir: true);

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final i = folderId.indexOf(':');
    final kind = i < 0 ? folderId : folderId.substring(0, i);
    final arg = i < 0 ? '' : folderId.substring(i + 1);
    final tracks = {'IncludeItemTypes': 'Audio', 'Recursive': 'true', 'Fields': _audioFields};
    switch (kind) {
      case '':
        final views = await _get('Users/$_uid/Views');
        final items = views is Map && views['Items'] is List ? (views['Items'] as List).whereType<Map>() : const <Map>[];
        return [
          for (final v in items)
            if (str(v['CollectionType']) == 'music') _dir('view:${str(v['Id'])}', str(v['Name'])),
          _dir('playlists', i18n.t('media_playlists')),
        ];
      case 'view':
        return [_dir('artists:$arg', i18n.t('media_artists')), _dir('albums:$arg', i18n.t('media_albums'))];
      case 'artists':
        final items = await _items('Artists/AlbumArtists', {'ParentId': arg, 'UserId': _uid, 'SortBy': 'SortName'});
        return [for (final a in items) _dir('artist:${str(a['Id'])}', str(a['Name']))];
      case 'artist':
        final items = await _items('Users/$_uid/Items', {
          'IncludeItemTypes': 'MusicAlbum',
          'Recursive': 'true',
          'ArtistIds': arg,
          'SortBy': 'ProductionYear,SortName',
        });
        return [for (final a in items) _dir('album:${str(a['Id'])}', str(a['Name']))];
      case 'albums':
        final items = await _items('Users/$_uid/Items', {'ParentId': arg, 'IncludeItemTypes': 'MusicAlbum', 'Recursive': 'true', 'SortBy': 'SortName'});
        return [for (final a in items) _dir('album:${str(a['Id'])}', str(a['Name']))];
      case 'album':
        final items = await _items('Users/$_uid/Items', {...tracks, 'ParentId': arg, 'SortBy': 'ParentIndexNumber,IndexNumber,SortName'});
        return [for (final t in items) embyTrackFile(t, jellyfin: jellyfin)];
      case 'playlists':
        final items = await _items('Users/$_uid/Items', {'IncludeItemTypes': 'Playlist', 'Recursive': 'true', 'SortBy': 'SortName'});
        return [
          for (final p in items)
            if (str(p['MediaType']).isEmpty || str(p['MediaType']) == 'Audio') _dir('playlist:${str(p['Id'])}', str(p['Name'])),
        ];
      case 'playlist':
        final items = await _items('Playlists/$arg/Items', {'UserId': _uid, 'Fields': _audioFields});
        return [
          for (final t in items)
            if (str(t['Type']) == 'Audio') embyTrackFile(t, jellyfin: jellyfin),
        ];
    }
    throw const CloudException('folder not found');
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    if (fileId.startsWith('cover:')) {
      final parts = fileId.split(':');
      final tag = parts.length > 2 ? parts.sublist(2).join(':') : '';
      return CloudLink(
        Uri.parse('$_base/Items/${Uri.encodeComponent(parts[1])}/Images/Primary')
            .replace(queryParameters: {'maxWidth': '500', 'quality': '90', if (tag.isNotEmpty) 'tag': tag})
            .toString(),
        headers: _headers,
        expires: DateTime.now().add(const Duration(days: 1)),
      );
    }
    // 歌词不是可直接播放的链接，只能经 readSmall 读取
    if (fileId.startsWith('lyrics:')) throw const CloudUnsupported();
    return CloudLink(
      '$_base/Audio/${Uri.encodeComponent(fileId)}/stream?static=true',
      headers: _headers,
      expires: DateTime.now().add(const Duration(days: 1)),
    );
  }

  /// `lyrics:` id 读取 Jellyfin 歌词并转成 LRC 字节，其它 id 按默认方式读取。
  @override
  Future<List<int>> readSmall(String fileId) {
    if (!fileId.startsWith('lyrics:')) return super.readSmall(fileId);
    return run(() async {
      final data = await _get('Audio/${Uri.encodeComponent(fileId.substring(7))}/Lyrics');
      return utf8.encode(jellyfinLyricsToLrc(data));
    });
  }
}
