import '../base.dart';
import 'utils.dart';

/// 歌手即 UP 主：按名字搜用户，再分页取他投稿的视频（按播放量）。
/// listen1 用的 /x/space/wbi/arc/search 匿名访问会被风控（-352），这里用不需签名的 /x/space/arc/list。
class BiSinger extends SingerApi {
  @override
  int get limit => 30;

  @override
  Future<Map<String, dynamic>?> find(String name) async {
    final data = await biGet(
      'https://api.bilibili.com/x/web-interface/search/type?${Uri(queryParameters: {'search_type': 'bili_user', 'keyword': name, 'page': '1'}).query}',
    );
    final result = data is Map && data['result'] is List ? data['result'] as List : const [];
    return pickSinger(name, [
      for (final u in result)
        if (u is Map)
          {
            'id': u['mid']?.toString() ?? '',
            'name': biText(u['uname']),
            'img': (u['upic']?.toString() ?? '').isEmpty ? null : biImage(u['upic']),
          },
    ]);
  }

  @override
  Future<Map<String, dynamic>> getSongs(String singerId, int page) async {
    final data = await biGet('https://api.bilibili.com/x/space/arc/list?mid=$singerId&pn=$page&ps=$limit');
    final archives = data is Map && data['archives'] is List ? data['archives'] as List : const [];
    final list = [
      for (final a in archives)
        if (a is Map && a['bvid'] != null)
          biSong(
            bvid: a['bvid'].toString(),
            aid: a['aid'],
            name: biText(a['title']),
            singer: biText((a['author'] as Map?)?['name']),
            img: a['pic'],
            duration: a['duration'],
          ),
    ];
    final total = (((data is Map ? data['page'] : null) as Map?)?['count'] as num?)?.toInt() ?? list.length;
    return {'list': list, 'total': total};
  }
}
