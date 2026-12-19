import '../base.dart';
import 'music_search.dart';
import 'utils.dart';

/// 排行榜：音乐区排行（ranking/v2，约 100 个视频，一页取完）。
/// 排行接口被风控（-352）时，退回到「音乐区播放最多」的视频搜索，分页取。
class BiLeaderboard extends LeaderboardApi {
  static const _boards = [
    {'id': 'bi__3', 'name': '音乐区排行榜', 'bangid': '3'},
  ];

  @override
  Future<Map<String, dynamic>> getBoards([int retryNum = 0]) async => {'list': _boards, 'source': 'bi'};

  @override
  Future<Map<String, dynamic>> getList(dynamic bangid, int page, [int retryNum = 0]) async {
    try {
      return await _ranking(bangid, page);
    } catch (_) {
      return _popularFallback(bangid, page);
    }
  }

  Future<Map<String, dynamic>> _popularFallback(dynamic bangid, int page) async {
    const limit = 20;
    final data = await BiMusicSearch.searchVideos('音乐', page, limit, order: 'click', tids: '$bangid');
    final result = data['result'] is List ? data['result'] as List : const [];
    final list = [
      for (final item in result)
        if (item is Map && item['type'] == 'video' && item['bvid'] != null) BiMusicSearch.songOf(item),
    ];
    final pages = data['numPages'] is num ? (data['numPages'] as num).toInt() : page;
    return {'total': pages * limit, 'list': list, 'limit': limit, 'page': page, 'source': 'bi'};
  }

  Future<Map<String, dynamic>> _ranking(dynamic bangid, int page) async {
    final data = await biGet('https://api.bilibili.com/x/web-interface/ranking/v2?rid=$bangid&type=all');
    final raw = data is Map && data['list'] is List ? data['list'] as List : const [];
    final list = [
      for (final item in raw)
        if (item is Map && item['bvid'] != null)
          biSong(
            bvid: item['bvid'].toString(),
            aid: item['aid'],
            name: biText(item['title']),
            singer: biText((item['owner'] as Map?)?['name']),
            img: item['pic'],
            duration: item['duration'],
          ),
    ];
    return {'total': list.length, 'list': page > 1 ? <Map<String, dynamic>>[] : list, 'limit': 100, 'page': page, 'source': 'bi'};
  }
}
