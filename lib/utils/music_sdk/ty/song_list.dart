import '../../index.dart' show formatPlayCount;
import '../base.dart';
import 'utils.dart';

/// 书单：排序为听友FM 的榜单（推荐、最新、热门、连载），标签为评书 / 小说的分类；
/// 打开一本书即列出它的全部集数。
class TySongList extends SongListApi {
  @override
  final List<Map<String, dynamic>> sortList = const [
    {'name': '推荐', 'tid': 'recommend', 'id': 'recommend'},
    {'name': '最新', 'tid': 'new', 'id': 'new'},
    {'name': '热门', 'tid': 'hot', 'id': 'hot'},
    {'name': '连载', 'tid': 'serial', 'id': 'serial'},
  ];

  /// 分类 id 为 `c<category>` 或 `c<category>t<type>`（与 tingshu 的分类表一致）。
  static const _groups = [
    ('评书', [
      ('c1', '全部评书'), ('c1t1', '单田芳'), ('c1t2', '刘兰芳'), ('c1t3', '田连元'),
      ('c1t4', '袁阔成'), ('c1t12', '粤语评书'), ('c1t13', '其他评书'),
    ]),
    ('小说', [
      ('c2', '全部小说'), ('c2t46', '玄幻奇幻'), ('c2t11', '武侠小说'), ('c2t19', '言情通俗'),
      ('c2t14', '恐怖惊悚'), ('c2t15', '历史军事'), ('c2t48', '悬疑灵异'), ('c2t49', '都市现代'),
      ('c2t50', '仙侠修仙'), ('c2t51', '科幻'), ('c2t36', '广播剧'),
    ]),
  ];

  @override
  Future<Map<String, dynamic>> getTags([int tryNum = 0]) async => {
        'tags': [
          for (final (name, list) in _groups)
            {
              'name': name,
              'list': [
                for (final (id, tagName) in list)
                  {'parent_id': name, 'parent_name': name, 'id': id, 'name': tagName, 'source': 'ty'},
              ],
            },
        ],
        'hotTag': <dynamic>[],
        'source': 'ty',
      };

  Map<String, dynamic> _listItem(Map book) => {
        'play_count': book['play_count'] == null ? null : formatPlayCount(book['play_count']),
        'id': book['id'].toString(),
        'author': tySinger(book),
        'name': tyText(book['title']),
        'time': '',
        'img': book['cover_url']?.toString() ?? '',
        'grade': null,
        'desc': tyText(book['intro'] ?? book['description']),
        'source': 'ty',
        'total': book['count'],
      };

  /// 接口不给总数，只给 has_more：有下一页时把总数报成「再多一页」，列表就会继续加载。
  Map<String, dynamic> _page(List items, int page, int limit, bool hasMore) {
    final list = [for (final b in items) if (b is Map && b['id'] != null) _listItem(b)];
    return {
      'list': list,
      'total': hasMore ? (page + 1) * limit : (page - 1) * limit + list.length,
      'page': page,
      'limit': limit,
      'source': 'ty',
    };
  }

  @override
  Future<Map<String, dynamic>> getList(String sortId, String tagId, int page, [int tryNum = 0]) async {
    final m = RegExp(r'^c(\d+)(?:t(\d+))?$').firstMatch(tagId);
    if (m != null) {
      final cat = m.group(1)!;
      final type = m.group(2);
      final body = await tyRequest('category', query: {
        'category': cat,
        'cat_id': cat,
        'page': page,
        'type': ?type,
        'type_id': ?type,
      });
      final items = body['data'] is List ? body['data'] as List : const [];
      final pages = (body['pages'] as num?)?.toInt() ?? page;
      return _page(items, page, items.isEmpty ? 20 : items.length, page < pages);
    }
    final body = await tyRequest('rank', query: {'section': sortId.isEmpty ? 'recommend' : sortId, 'page': page});
    final items = body['items'] is List ? body['items'] as List : const [];
    return _page(items, page, items.isEmpty ? 20 : items.length, body['has_more'] == true);
  }

  @override
  Future<Map<String, dynamic>> search(String text, int page, [dynamic limit = 20, int retryNum = 0]) async {
    final body = await tyRequest('search', json: {'keyword': text, 'page': page});
    final items = body['results'] is List ? body['results'] as List : const [];
    return _page(items, page, items.isEmpty ? 20 : items.length, body['has_more'] == true);
  }

  /// id 为书 id，或带 `/album/<id>` 的网页链接。整本书一页取完（章节接口不分页）。
  @override
  Future<Map<String, dynamic>> getListDetail(String id, int page, [int tryNum = 0]) async {
    final albumId = RegExp(r'album/(\d+)').firstMatch(id)?.group(1) ?? RegExp(r'\d{4,}').firstMatch(id)?.group(0);
    if (albumId == null) throw TyApiException('听友FM: unsupported list id');
    final results = await Future.wait([tyRequest('album/$albumId'), tyRequest('chapters/$albumId')]);
    final book = {...results[0], 'id': results[0]['id'] ?? albumId};
    final chapters = results[1]['chapters'] is List ? results[1]['chapters'] as List : const [];
    final list = page > 1
        ? <Map<String, dynamic>>[]
        : [for (final c in chapters) if (c is Map && c['index'] != null) tySong(book: book, chapter: c)];
    return {
      'list': list,
      'page': page,
      'limit': chapters.isEmpty ? 1 : chapters.length,
      'total': chapters.length,
      'source': 'ty',
      'info': {
        'name': tyText(book['title']),
        'img': book['cover_url']?.toString() ?? '',
        'desc': tyText(book['intro'] ?? book['description']),
        'author': tySinger(book),
        'play_count': book['play_count'] == null ? null : formatPlayCount(book['play_count']),
      },
    };
  }
}
