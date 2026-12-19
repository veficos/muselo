import '../../common.dart' show formatPlayTime;
import '../../index.dart' show decodeName;
import '../../request.dart';

/// 听友FM（参考 tingshu 的 TingYouApi）：有声书平台，「歌单」就是一本书，书里的每一集是一首歌。
/// songmid 为 `书id_集序号`（集序号从 1 开始，与 play 接口的 chapter_idx 一致）。
/// 主域 tingyoufm.com，旧域 tingyou.fm 作备用；play 接口缺少 x-listening-timezone 头会返回 404。
const tyApiBases = ['https://tingyoufm.com/listening-api/', 'https://tingyou.fm/listening-api/'];
const tyHeaders = {'User-Agent': 'TingYou-Android/1.0', 'x-listening-timezone': 'Asia/Shanghai'};

String? _preferredBase;

/// 依次尝试各个域名，成功的域名本次运行内优先；HTTP 4xx 不换域名直接报错。
Future<Map<String, dynamic>> tyRequest(String path, {Map<String, dynamic>? query, Map<String, dynamic>? json, Map<String, dynamic>? form}) async {
  final bases = [?_preferredBase, ...tyApiBases.where((b) => b != _preferredBase)];
  Object? lastError;
  for (final base in bases) {
    final uri = Uri.parse('$base$path').replace(queryParameters: query?.map((k, v) => MapEntry(k, '$v')));
    try {
      final resp = await httpFetch(
        uri.toString(),
        RequestOptions(
          method: json != null || form != null ? 'post' : 'get',
          headers: {...tyHeaders, if (json != null) 'Content-Type': 'application/json'},
          body: json,
          form: form,
          cache: 'default',
        ),
      ).promise;
      if (resp.statusCode >= 400 && resp.statusCode < 500) throw TyApiException('听友FM: HTTP ${resp.statusCode}');
      if (!resp.ok || resp.body is! Map) {
        lastError = TyApiException('听友FM: HTTP ${resp.statusCode}');
        continue;
      }
      _preferredBase = base;
      return Map<String, dynamic>.from(resp.body as Map);
    } on TyApiException {
      rethrow;
    } on RequestCancelledException {
      rethrow;
    } catch (e) {
      lastError = e;
    }
  }
  throw lastError ?? TyApiException('听友FM: request failed');
}

class TyApiException implements Exception {
  final String message;
  TyApiException(this.message);
  @override
  String toString() => message;
}

String tyText(dynamic value) => decodeName(value?.toString() ?? '').trim();

/// 主播（演播者）优先，没有时用原著作者。
String tySinger(Map book) {
  final teller = tyText(book['teller']);
  return teller.isNotEmpty ? teller : tyText(book['author']);
}

/// 一集 → 旧格式歌曲信息；音质只有一档。
Map<String, dynamic> tySong({required Map book, required Map chapter}) {
  final duration = chapter['duration'];
  return {
    'name': tyText(chapter['title']),
    'singer': tySinger(book),
    'albumName': tyText(book['title']),
    'albumId': book['id']?.toString() ?? '',
    'source': 'ty',
    'interval': duration is num ? formatPlayTime(duration.toInt()) : null,
    'songmid': '${book['id']}_${chapter['index']}',
    'img': book['cover_url']?.toString() ?? '',
    'lrc': null,
    'types': [
      {'type': '128k', 'size': null},
    ],
    '_types': {
      '128k': {'size': null},
    },
    'typeUrl': <String, dynamic>{},
  };
}

/// songmid → (书id, 集序号)。
(String, String) tyParseSongmid(String songmid) {
  final i = songmid.lastIndexOf('_');
  if (i <= 0) throw TyApiException('听友FM: bad song id $songmid');
  return (songmid.substring(0, i), songmid.substring(i + 1));
}

/// 取一集的音频直链（签名短效，不能长期缓存）。
Future<String> tyResolveMusicUrl(String songmid) async {
  final (albumId, index) = tyParseSongmid(songmid);
  final body = await tyRequest('play', form: {'album_id': albumId, 'chapter_idx': index});
  final url = (body['play_url'] ?? body['playUrl'])?.toString() ?? '';
  if (url.isEmpty) throw TyApiException('听友FM: no play url');
  return url;
}
