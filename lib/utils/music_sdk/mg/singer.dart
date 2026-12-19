import '../../request.dart';
import '../base.dart';
import 'music_info.dart' show filterMusicInfoList;
import 'music_search.dart' as ms;

/// 咪咕歌手：用歌曲搜索结果里的 singerList 找到歌手 id，再用 singer_songs.do 分页取歌曲
/// （参考 listen1 migu.js 的 mg_artist）。歌曲条目与排行榜同构，用 filterMusicInfoList 解析。
class MgSinger extends SingerApi {
  @override
  Future<Map<String, dynamic>?> find(String name) async {
    final body = await ms.musicSearch.musicSearch(name, 1, 20);
    final data = body is Map ? body['songResultData'] : null;
    final groups = data is Map && data['resultList'] is List ? data['resultList'] as List : const [];
    final seen = <String>{};
    return pickSinger(name, [
      for (final g in groups)
        for (final s in (g is List ? g : [g]).whereType<Map>())
          for (final a in (s['singerList'] is List ? s['singerList'] as List : const []).whereType<Map>())
            if (seen.add((a['id'] ?? a['singerId'])?.toString() ?? ''))
              {'id': (a['id'] ?? a['singerId'])?.toString() ?? '', 'name': a['name']?.toString() ?? ''},
    ]);
  }

  @override
  Future<Map<String, dynamic>> getSongs(String singerId, int page) async {
    final body = (await httpFetch(
      'https://app.c.nf.migu.cn/MIGUM2.0/v1.0/content/singer_songs.do?pageNo=$page&pageSize=$limit&resourceType=2&singerId=$singerId',
    ).promise)
        .body;
    if (body is! Map || body['songlist'] is! List) throw Exception('mg singer songs failed');
    String? img;
    final singer = body['singer'];
    if (singer is Map && singer['imgs'] is List) {
      final imgs = (singer['imgs'] as List).whereType<Map>().map((e) => e['img']?.toString()).whereType<String>().toList();
      if (imgs.isNotEmpty) img = imgs.length > 1 ? imgs[1] : imgs.first;
    }
    return {
      'list': filterMusicInfoList(body['songlist']),
      'total': int.tryParse(body['songNum']?.toString() ?? '') ?? 0,
      'img': ?img,
    };
  }
}
