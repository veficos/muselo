import '../../legacy_undefined.dart';
import '../base.dart';
import 'utils.dart';

/// 视频搜索：一个视频算一首歌（多 P 视频播放第一 P，整个视频可以作为歌单打开）。
class BiMusicSearch extends MusicSearchApi {
  static const _limit = 20;

  static Map<String, dynamic> songOf(Map item) => biSong(
        bvid: item['bvid'].toString(),
        aid: item['aid'] ?? item['id'],
        name: biText(item['title']),
        singer: biText(item['author']),
        img: item['pic'],
        duration: item['duration'],
      );

  /// 视频搜索的原始结果（歌单列表也用它找「歌单」视频）。
  static Future<Map> searchVideos(String keyword, int page, int limit, {String order = '', String tids = ''}) async {
    final query = {
      'search_type': 'video',
      'keyword': keyword,
      'page': '$page',
      'page_size': '$limit',
      'order': order,
      'tids': tids,
    };
    final data = await biGet('https://api.bilibili.com/x/web-interface/search/type?${Uri(queryParameters: query).query}');
    return data is Map ? data : const {};
  }

  @override
  Future<Map<String, dynamic>> search(
    String str, [
    int page = 1,
    dynamic limit = legacyUndefined,
    int retryNum = 0,
  ]) async {
    final size = limit is int && limit > 0 ? limit : _limit;
    final data = await searchVideos(str, page, size);
    final result = data['result'] is List ? data['result'] as List : const [];
    final list = [
      for (final item in result)
        if (item is Map && item['type'] == 'video' && item['bvid'] != null) songOf(item),
    ];
    final total = (data['numResults'] as num?)?.toInt() ?? list.length;
    return {
      'list': list,
      'allPage': (data['numPages'] as num?)?.toInt() ?? 1,
      'total': total,
      'limit': size,
      'source': 'bi',
    };
  }
}
