import '../../request.dart';
import '../base.dart';
import 'music_search.dart' as ms;

/// QQ 音乐歌手：用歌曲搜索结果里的歌手 mid 找到歌手，再用 musichall.song_list_server 分页取歌曲
/// （参考 listen1 qq.js 的 get_singer_detail_info）。歌曲条目与搜索结果同构，直接用搜索的解析。
class TxSinger extends SingerApi {
  @override
  Future<Map<String, dynamic>?> find(String name) async {
    final data = await ms.musicSearch.musicSearch(name, 1, 20);
    final body = data is Map ? data['body'] : null;
    final song = body is Map ? body['song'] : null;
    final songs = song is Map && song['list'] is List ? song['list'] as List : const [];
    final seen = <String>{};
    return pickSinger(name, [
      for (final s in songs.whereType<Map>())
        for (final a in (s['singer'] is List ? s['singer'] as List : const []).whereType<Map>())
          if (seen.add(a['mid']?.toString() ?? ''))
            {
              'id': a['mid']?.toString() ?? '',
              'name': a['name']?.toString() ?? '',
              'img': 'https://y.gtimg.cn/music/photo_new/T001R300x300M000${a['mid']}.jpg',
            },
    ]);
  }

  @override
  Future<Map<String, dynamic>> getSongs(String singerId, int page) async {
    final body = (await httpFetch(
      'https://u.y.qq.com/cgi-bin/musicu.fcg',
      RequestOptions(method: 'post', body: {
        'comm': {'ct': 24, 'cv': 0},
        'singer': {
          'module': 'musichall.song_list_server',
          'method': 'GetSingerSongList',
          'param': {'order': 1, 'singerMid': singerId, 'begin': (page - 1) * limit, 'num': limit},
        },
      }),
    ).promise)
        .body;
    final singer = body is Map ? body['singer'] : null;
    final data = singer is Map ? singer['data'] : null;
    if (data is! Map || data['songList'] is! List) throw Exception('tx singer songs failed');
    final raw = [for (final i in (data['songList'] as List).whereType<Map>()) if (i['songInfo'] is Map) i['songInfo']];
    return {'list': ms.musicSearch.handleResult(raw), 'total': int.tryParse(data['totalNum']?.toString() ?? '') ?? raw.length};
  }
}
