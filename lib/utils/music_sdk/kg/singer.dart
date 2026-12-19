import '../../legacy_string.dart' show legacyEncodeURIComponent;
import '../../request.dart';
import '../base.dart';
import 'leaderboard.dart' show KgLeaderboard;

/// 酷狗歌手：mobilecdn 的歌手搜索、歌手信息与歌手歌曲（参考 listen1 kugou.js）。
class KgSinger extends SingerApi {
  final _board = KgLeaderboard();

  @override
  Future<Map<String, dynamic>?> find(String name) async {
    final body = (await httpFetch(
      'http://mobilecdn.kugou.com/api/v3/search/singer?keyword=${legacyEncodeURIComponent(name)}&page=1&pagesize=10&format=json',
    ).promise)
        .body;
    if (body is! Map || body['data'] is! List) return null;
    final picked = pickSinger(name, [
      for (final a in (body['data'] as List).whereType<Map>()) {'id': a['singerid']?.toString() ?? '', 'name': a['singername']?.toString() ?? ''},
    ]);
    if (picked == null) return null;
    // 头像在歌手信息接口里；取不到也不影响歌曲列表。
    try {
      final info = (await httpFetch('http://mobilecdnbj.kugou.com/api/v3/singer/info?singerid=${picked['id']}').promise).body;
      final img = info is Map && info['data'] is Map ? (info['data'] as Map)['imgurl']?.toString() : null;
      if (img != null && img.isNotEmpty) picked['img'] = img.replaceAll('{size}', '400');
    } catch (_) {}
    return picked;
  }

  @override
  Future<Map<String, dynamic>> getSongs(String singerId, int page) async {
    final body = (await httpFetch('http://mobilecdnbj.kugou.com/api/v3/singer/song?singerid=$singerId&page=$page&pagesize=$limit').promise).body;
    final data = body is Map ? body['data'] : null;
    if (data is! Map || data['info'] is! List) throw Exception('kg singer songs failed');
    // 歌手歌曲接口没有 songname / authors，歌名与歌手在 filename「歌手 - 歌名」里；其余字段与排行榜一致，
    // 补齐后交给排行榜的解析。
    final raw = [
      for (final m in (data['info'] as List).whereType<Map>())
        () {
          final filename = m['filename']?.toString() ?? '';
          final i = filename.indexOf(' - ');
          final singer = i < 0 ? '' : filename.substring(0, i);
          return <String, dynamic>{
            ...m.cast<String, dynamic>(),
            'songname': i < 0 ? filename : filename.substring(i + 3),
            'authors': [
              for (final s in singer.split('、'))
                if (s.trim().isNotEmpty) {'author_name': s.trim()},
            ],
            'remark': m['album_name'] ?? '',
          };
        }(),
    ];
    return {'list': _board.filterData(raw), 'total': int.tryParse(data['total']?.toString() ?? '') ?? raw.length};
  }
}
