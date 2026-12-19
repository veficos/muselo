import '../../legacy_string.dart' show legacyEncodeURIComponent;
import '../../request.dart';
import '../base.dart';
import 'music_search.dart' as ms;

const _headers = {
  'Referer': 'https://music.163.com/',
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36',
};

/// 网易云歌手：网页版歌手搜索（type=100）与 v1/artist/songs 分页（参考 listen1 netease.js 的 ne_artist，
/// 那里只取 50 首热门，这里按热度分页取全部）。
class WySinger extends SingerApi {
  @override
  Future<Map<String, dynamic>?> find(String name) async {
    final body = (await httpFetch(
      'https://music.163.com/api/search/get/web?s=${legacyEncodeURIComponent(name)}&type=100&offset=0&limit=10',
      RequestOptions(headers: _headers),
    ).promise)
        .body;
    final result = body is Map ? body['result'] : null;
    final artists = result is Map && result['artists'] is List ? result['artists'] as List : const [];
    return pickSinger(name, [
      for (final a in artists.whereType<Map>())
        {
          'id': a['id']?.toString() ?? '',
          'name': a['name']?.toString() ?? '',
          'alias': a['alias'] is List ? a['alias'] as List : const [],
          'img': a['picUrl']?.toString(),
        },
    ]);
  }

  @override
  Future<Map<String, dynamic>> getSongs(String singerId, int page) async {
    final body = (await httpFetch(
      'https://music.163.com/api/v1/artist/songs?id=$singerId&offset=${(page - 1) * limit}&limit=$limit&order=hot&private_cloud=true&work_type=1',
      RequestOptions(headers: _headers),
    ).promise)
        .body;
    if (body is! Map || body['songs'] is! List) throw Exception('wy singer songs failed');
    // 歌曲条目与搜索结果里的 simpleSongData 同构（带 privilege），套一层后交给搜索的解析。
    final raw = [
      for (final s in (body['songs'] as List).whereType<Map>())
        {
          'baseInfo': {'simpleSongData': s},
        },
    ];
    return {'list': ms.musicSearch.handleResult(raw), 'total': int.tryParse(body['total']?.toString() ?? '') ?? raw.length};
  }
}
