import '../../index.dart' show formatPlayCount;
import '../../request.dart';
import '../base.dart';
import 'music_search.dart';
import 'utils.dart';

/// 歌单：哔哩哔哩的音频区歌单已下线（listen1 用的接口只返回网页），改用两种「歌单」：
/// - 收藏夹：`ml<id>`、`favlist?fid=<id>`、`media_id=<id>` 或纯数字；
/// - 多 P 视频（每一 P 一首）：`BV号`、`av号` 或视频链接。
/// 浏览列表是音乐区里的「歌单」类视频（多为合集），打开后按分 P 列出。
class BiSongList extends SongListApi {
  static const _limit = 20;

  @override
  final List<Map<String, dynamic>> sortList = const [
    {'name': '最多播放', 'tid': 'click', 'id': 'click'},
    {'name': '最新发布', 'tid': 'pubdate', 'id': 'pubdate'},
  ];

  @override
  Future<Map<String, dynamic>> getTags([int tryNum = 0]) async => {'tags': <dynamic>[], 'hotTag': <dynamic>[], 'source': 'bi'};

  Map<String, dynamic> _listItem(Map item) => {
        'play_count': formatPlayCount(item['play'] ?? 0),
        'id': item['bvid'].toString(),
        'author': biText(item['author']),
        'name': biText(item['title']),
        'time': '',
        'img': biImage(item['pic']),
        'grade': null,
        'desc': biText(item['description']),
        'source': 'bi',
        'total': null,
      };

  Future<Map<String, dynamic>> _videoLists(String keyword, int page, String order, {String tids = ''}) async {
    final data = await BiMusicSearch.searchVideos(keyword, page, _limit, order: order, tids: tids);
    final result = data['result'] is List ? data['result'] as List : const [];
    return {
      'list': [
        for (final item in result)
          if (item is Map && item['type'] == 'video' && item['bvid'] != null) _listItem(item),
      ],
      'total': (data['numResults'] as num?)?.toInt() ?? 0,
      'page': page,
      'limit': _limit,
      'source': 'bi',
    };
  }

  @override
  Future<Map<String, dynamic>> getList(String sortId, String tagId, int page, [int tryNum = 0]) =>
      _videoLists('歌单', page, sortId.isEmpty ? 'click' : sortId, tids: '3');

  @override
  Future<Map<String, dynamic>> search(String text, int page, [dynamic limit = 20, int retryNum = 0]) =>
      _videoLists('$text 歌单', page, '');

  @override
  Future<Map<String, dynamic>> getListDetail(String id, int page, [int tryNum = 0]) async {
    var text = id.trim();
    if (text.contains('b23.tv')) {
      // 分享短链接：跟随跳转取真实地址
      final m = RegExp(r'https?://b23\.tv/\w+').firstMatch(text);
      if (m != null) {
        final resp = await httpFetch(m.group(0)!, RequestOptions(headers: await biApiHeaders(), cache: 'default')).promise;
        text = '${resp.url} ${resp.rawBody.length > 4000 ? resp.rawBody.substring(0, 4000) : resp.rawBody}';
      }
    }
    final bv = RegExp(r'BV[0-9A-Za-z]{10}').firstMatch(text)?.group(0);
    if (bv != null) return _video(bv, page);
    final av = RegExp(r'(?:^|[^0-9A-Za-z])av(\d+)', caseSensitive: false).firstMatch(text)?.group(1);
    if (av != null) {
      final data = await biGet('https://api.bilibili.com/x/web-interface/view?aid=$av');
      return _video((data as Map)['bvid'].toString(), page);
    }
    final fav = RegExp(r'(?:ml|fid=|media_id=)(\d+)').firstMatch(text)?.group(1) ??
        RegExp(r'^\d+$').firstMatch(text)?.group(0);
    if (fav != null) return _favorites(fav, page);
    throw Exception('bilibili: unsupported list id');
  }

  /// 多 P 视频：每一 P 一首；单 P 视频就是一首。
  Future<Map<String, dynamic>> _video(String bvid, int page) async {
    final view = await biView(bvid);
    final owner = biText((view['owner'] as Map?)?['name']);
    final title = biText(view['title']);
    final pages = view['pages'] is List ? view['pages'] as List : const [];
    final multi = pages.length > 1;
    final list = page > 1
        ? <Map<String, dynamic>>[]
        : [
            for (final p in pages)
              if (p is Map)
                biSong(
                  bvid: bvid,
                  aid: view['aid'],
                  cid: multi ? p['cid'] : null,
                  name: multi ? biText(p['part']) : title,
                  singer: owner,
                  img: view['pic'],
                  duration: p['duration'],
                ),
          ];
    return {
      'list': list,
      'page': page,
      'limit': pages.isEmpty ? 1 : pages.length,
      'total': pages.length,
      'source': 'bi',
      'info': {
        'name': title,
        'img': biImage(view['pic']),
        'desc': biText(view['desc']),
        'author': owner,
        'play_count': formatPlayCount(((view['stat'] as Map?)?['view']) ?? 0),
      },
    };
  }

  /// 公开的收藏夹（不公开的需要登录，接口会报错）。
  Future<Map<String, dynamic>> _favorites(String mediaId, int page) async {
    final data = await biGet('https://api.bilibili.com/x/v3/fav/resource/list?media_id=$mediaId&pn=$page&ps=$_limit&platform=web');
    final info = (data is Map ? data['info'] : null) as Map? ?? const {};
    final medias = data is Map && data['medias'] is List ? data['medias'] as List : const [];
    return {
      'list': [
        for (final m in medias)
          // type 2 为视频；attr 非 0 是已失效的视频
          if (m is Map && m['type'] == 2 && m['attr'] == 0 && m['bvid'] != null)
            biSong(
              bvid: m['bvid'].toString(),
              aid: m['id'],
              name: biText(m['title']),
              singer: biText((m['upper'] as Map?)?['name']),
              img: m['cover'],
              duration: m['duration'],
            ),
      ],
      'page': page,
      'limit': _limit,
      'total': (info['media_count'] as num?)?.toInt() ?? medias.length,
      'source': 'bi',
      'info': {
        'name': biText(info['title']),
        'img': biImage(info['cover']),
        'desc': biText(info['intro']),
        'author': biText((info['upper'] as Map?)?['name']),
        'play_count': formatPlayCount(((info['cnt_info'] as Map?)?['play']) ?? 0),
      },
    };
  }
}
