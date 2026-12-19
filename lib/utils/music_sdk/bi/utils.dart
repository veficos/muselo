import 'dart:math';

import '../../common.dart' show formatPlayTime;
import '../../index.dart' show decodeName;
import '../../request.dart';

/// 哔哩哔哩（参考 listen1 的 bilibili.js）：歌曲就是视频（多 P 视频的每一 P 是一首），
/// songmid 为 `BV号`（单 P 或第一 P），多 P 时为 `BV号_cid`；音频区的旧歌曲为 `au<sid>`。
/// 音频 CDN 要求带 Referer，播放与下载都用 [biMediaHeaders]。
const biReferer = 'https://www.bilibili.com/';
const biUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

/// 播放、下载哔哩哔哩音频时必须带的请求头（没有 Referer 时 CDN 返回 403）。
const biMediaHeaders = {'Referer': biReferer, 'User-Agent': biUserAgent};

/// 匿名访问也需要 buvid3 / buvid4，否则搜索等接口容易被风控：先向 finger/spi 领取，失败时用随机值。
String _randomBuvid3() {
  final r = Random.secure();
  String hex(int n) => List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join().toUpperCase();
  return '${hex(8)}-${hex(4)}-${hex(4)}-${hex(4)}-${hex(17)}infoc';
}

String? _cookie;
Future<String>? _cookieLoading;

Future<String> _biCookie({bool refresh = false}) {
  if (refresh) _cookie = null;
  final c = _cookie;
  if (c != null) return Future.value(c);
  return _cookieLoading ??= () async {
    var cookie = 'buvid3=${_randomBuvid3()}';
    try {
      final resp = await httpFetch(
        'https://api.bilibili.com/x/frontend/finger/spi',
        RequestOptions(headers: {'User-Agent': biUserAgent, 'Referer': biReferer}, cache: 'default'),
      ).promise;
      final data = resp.body is Map ? resp.body['data'] : null;
      if (data is Map && data['b_3'] != null) cookie = 'buvid3=${data['b_3']}; buvid4=${Uri.encodeComponent('${data['b_4']}')}';
    } catch (_) {}
    return _cookie = cookie;
  }().whenComplete(() => _cookieLoading = null);
}

Future<Map<String, String>> biApiHeaders({bool refresh = false}) async => {
      'User-Agent': biUserAgent,
      'Referer': biReferer,
      'Origin': 'https://www.bilibili.com',
      'Cookie': await _biCookie(refresh: refresh),
    };

/// 请求哔哩哔哩接口，返回 data；code 不为 0 时抛错（附带接口给的 message）。
/// 风控（-352 / -412）时换一组 buvid 重试一次。
Future<dynamic> biGet(String url, {bool retried = false}) async {
  final resp = await httpFetch(url, RequestOptions(headers: await biApiHeaders(refresh: retried), cache: 'default')).promise;
  final body = resp.body;
  final code = body is Map ? body['code'] : resp.statusCode;
  if (!retried && (code == -352 || code == -412 || resp.statusCode == 412)) return biGet(url, retried: true);
  if (body is! Map) throw Exception('bilibili: bad response ${resp.statusCode}');
  if (code != 0) throw Exception('bilibili: ${body['message'] ?? body['msg'] ?? code}');
  return body['data'];
}

final _tags = RegExp(r'<[^>]+>');

/// 搜索结果的标题带 `<em class="keyword">` 高亮与 HTML 实体。
String biText(dynamic value) => decodeName((value?.toString() ?? '').replaceAll(_tags, ''));

/// 封面地址补全协议（接口常给 `//i0.hdslb.com/...`）。
String biImage(dynamic value) {
  final s = value?.toString() ?? '';
  if (s.startsWith('//')) return 'https:$s';
  if (s.startsWith('http://')) return 'https://${s.substring(7)}';
  return s;
}

/// 时长：秒数，或搜索结果里的 `分:秒`（分钟可以超过 60，秒不补零）。
int biSeconds(dynamic value) {
  if (value is num) return value.toInt();
  final parts = (value?.toString() ?? '').split(':').map((e) => int.tryParse(e.trim()) ?? 0).toList();
  return parts.fold(0, (sum, p) => sum * 60 + p);
}

/// 构造旧格式歌曲信息。音质只分两档：128k 约 132kbps，320k 取能拿到的最高码率（匿名一般 192kbps）。
Map<String, dynamic> biSong({
  required String bvid,
  dynamic aid,
  dynamic cid,
  required String name,
  required String singer,
  dynamic img,
  dynamic duration,
}) {
  final cidText = cid?.toString() ?? '';
  return {
    'name': name,
    'singer': singer,
    'albumName': '',
    'albumId': '',
    'source': 'bi',
    'interval': formatPlayTime(biSeconds(duration)),
    'songmid': cidText.isEmpty ? bvid : '${bvid}_$cidText',
    'aid': aid?.toString() ?? '',
    'img': biImage(img),
    'lrc': null,
    'types': [
      {'type': '128k', 'size': null},
      {'type': '320k', 'size': null},
    ],
    '_types': {
      '128k': {'size': null},
      '320k': {'size': null},
    },
    'typeUrl': <String, dynamic>{},
  };
}

/// songmid → (bvid, cid)；音频区歌曲返回 (`au<sid>`, null)。
(String, String?) biParseSongmid(String songmid) {
  final m = RegExp(r'^(BV[0-9A-Za-z]{10})(?:_(\d+))?$').firstMatch(songmid);
  if (m == null) return (songmid, null);
  return (m.group(1)!, m.group(2));
}

final Map<String, Map<String, dynamic>> _viewCache = {};

/// 视频信息（标题、UP 主、分 P 列表、aid）。同一视频短时间内多次用到（播放、评论），缓存一份。
Future<Map<String, dynamic>> biView(String bvid) async {
  final cached = _viewCache[bvid];
  if (cached != null) return cached;
  final data = await biGet('https://api.bilibili.com/x/web-interface/view?bvid=$bvid');
  if (data is! Map) throw Exception('bilibili: video not found');
  if (_viewCache.length > 100) _viewCache.clear();
  return _viewCache[bvid] = Map<String, dynamic>.from(data);
}
