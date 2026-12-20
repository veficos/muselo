import '../../index.dart' show formatPlayCount;
import '../base.dart';
import '../songlist_filter.dart';
import 'utils.dart';

/// 听友FM 的一个大类（有声小说 / 评书）及其类型。
typedef TyCategory = ({String id, String name, List<({String id, String name})> types});

/// 书单：排序栏是听友FM 的两个大类「有声小说」「评书」；分类是该大类的类型（可多选，取并集）、
/// 排序方式（综合排序、播放最多…）与连载状态，三组可组合筛选。打开一本书即列出它的全部集数。
class TySongList extends SongListApi {
  /// 发请求的函数（测试时替换）；默认 [tyRequest]。
  final Future<Map<String, dynamic>> Function(String path, Map<String, dynamic>? query) _get;
  TySongList({Future<Map<String, dynamic>> Function(String path, Map<String, dynamic>? query)? request})
      : _get = request ?? ((path, query) => tyRequest(path, query: query));

  @override
  final List<Map<String, dynamic>> sortList = const [
    {'name': '有声小说', 'tid': 'ty_novel', 'id': '2'},
    {'name': '评书', 'tid': 'ty_pingshu', 'id': '1'},
  ];

  /// 类型（`t:`）可多选；排序（`s:`）与状态（`st:`）单选，不选即「综合排序」「全部状态」。
  @override
  Set<String> get multiSelectTagGroups => const {'t'};

  /// filters 接口取不到时用的内置筛选项（2026-12 抓取）。
  static const List<TyCategory> fallbackCategories = [
    (id: '2', name: '有声小说', types: [
      (id: '46', name: '玄幻奇幻'), (id: '11', name: '武侠小说'), (id: '19', name: '言情通俗'), (id: '21', name: '相声小品'),
      (id: '14', name: '恐怖惊悚'), (id: '17', name: '官场商战'), (id: '15', name: '历史军事'), (id: '9', name: '百家讲坛'),
      (id: '16', name: '刑侦反腐'), (id: '10', name: '有声文学'), (id: '18', name: '人物纪实'), (id: '36', name: '广播剧'),
      (id: '22', name: '英文读物'), (id: '23', name: '轻音清心'), (id: '31', name: '二人转'), (id: '33', name: '健康养生'),
      (id: '34', name: '综艺娱乐'), (id: '40', name: '头条'), (id: '38', name: '戏曲'), (id: '41', name: '脱口秀'),
      (id: '42', name: '商业财经'), (id: '43', name: '亲子教育'), (id: '44', name: '教育培训'), (id: '45', name: '时尚生活'),
      (id: '20', name: '童话寓言'), (id: '47', name: '未分类'), (id: '48', name: '悬疑灵异'), (id: '49', name: '都市现代'),
      (id: '50', name: '仙侠修仙'), (id: '51', name: '科幻'), (id: '52', name: '末世'), (id: '53', name: '历史架空'),
      (id: '54', name: '青春校园'), (id: '55', name: '女生爱听'), (id: '56', name: '古代言情'), (id: '57', name: '耽美'),
    ]),
    (id: '1', name: '评书', types: [
      (id: '1', name: '单田芳'), (id: '2', name: '刘兰芳'), (id: '3', name: '田连元'), (id: '4', name: '袁阔成'),
      (id: '5', name: '连丽如'), (id: '8', name: '孙一'), (id: '30', name: '王子封臣'), (id: '25', name: '马长辉'),
      (id: '26', name: '昊儒书场'), (id: '27', name: '王军'), (id: '28', name: '王玥波'), (id: '29', name: '石连君'),
      (id: '12', name: '粤语评书'), (id: '35', name: '关永超'), (id: '6', name: '张少佐'), (id: '7', name: '田战义'),
      (id: '13', name: '其他评书'),
    ]),
  ];
  static const List<({String id, String name})> fallbackSorts = [
    (id: 'comprehensive', name: '综合排序'), (id: 'popular', name: '播放最多'), (id: 'updated', name: '最近更新'), (id: 'new', name: '最新发布'),
  ];
  static const List<({String id, String name})> fallbackStatuses = [(id: '0', name: '已完结'), (id: '1', name: '连载中')];

  List<TyCategory> _categories = fallbackCategories;
  List<({String id, String name})> _sorts = fallbackSorts;
  List<({String id, String name})> _statuses = fallbackStatuses;
  Future<void>? _filtersLoading;
  bool _filtersLoaded = false;

  /// 取一次筛选项（大类、类型、排序、状态）；失败时用内置的，下次再试。
  Future<void> _loadFilters() {
    if (_filtersLoaded) return Future.value();
    return _filtersLoading ??= () async {
      try {
        final body = await _get('filters', null);
        List<({String id, String name})> pairs(dynamic list, String idKey) => [
              if (list is List)
                for (final e in list)
                  if (e is Map && e[idKey] != null && tyText(e['name']).isNotEmpty) (id: e[idKey].toString(), name: tyText(e['name'])),
            ];
        final categories = <TyCategory>[
          if (body['categories'] is List)
            for (final c in body['categories'] as List)
              if (c is Map && c['id'] != null) (id: c['id'].toString(), name: tyText(c['name']), types: pairs(c['types'], 'id')),
        ];
        if (categories.isNotEmpty) _categories = categories;
        final sorts = pairs(body['sorts'], 'key');
        if (sorts.isNotEmpty) _sorts = sorts;
        final statuses = pairs(body['statuses'], 'key');
        if (statuses.isNotEmpty) _statuses = statuses;
        _filtersLoaded = true;
      } catch (_) {
      } finally {
        _filtersLoading = null;
      }
    }();
  }

  String _categoryOf(String sortId) => _categories.any((c) => c.id == sortId) ? sortId : '2';

  Set<String> _typeIdsOf(String category) => {
        for (final c in _categories)
          if (c.id == category)
            for (final t in c.types) t.id,
      };

  @override
  String normalizeTagId(String sortId, String tagId) {
    final types = _typeIdsOf(_categoryOf(sortId));
    return [
      for (final p in filterTagParts(tagId))
        if (filterGroupOf(p) != 't' || types.contains(p.substring(2))) p,
    ].join('|');
  }

  @override
  Future<Map<String, dynamic>> getTags([int tryNum = 0]) async {
    await _loadFilters();
    Map<String, dynamic> tag(String group, String groupName, ({String id, String name}) t) =>
        {'parent_id': group, 'parent_name': groupName, 'id': '$group:${t.id}', 'name': t.name, 'source': 'ty'};
    return {
      'tags': [
        for (final c in _categories)
          {
            // 只在对应大类（排序）下显示，标题不必重复大类名
            'name': '分类',
            'sortId': c.id,
            'list': [for (final t in c.types) tag('t', c.name, t)],
          },
        {
          'name': '排序',
          'list': [for (final t in _sorts) tag('s', '排序', t)],
        },
        {
          'name': '状态',
          'list': [for (final t in _statuses) tag('st', '状态', t)],
        },
      ],
      'hotTag': <dynamic>[],
      'source': 'ty',
    };
  }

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

  /// [sortId] 为大类（2 有声小说 / 1 评书），[tagId] 为筛选条件（见 songlist_filter.dart）。
  /// 多个类型用重复的 `type` 参数传给服务端，返回它们的并集。
  @override
  Future<Map<String, dynamic>> getList(String sortId, String tagId, int page, [int tryNum = 0]) async {
    await _loadFilters();
    final category = _categoryOf(sortId);
    final valid = _typeIdsOf(category);
    final types = [for (final t in filterValuesOf(tagId, 't')) if (valid.contains(t)) t];
    final sort = filterValuesOf(tagId, 's').firstOrNull ?? 'comprehensive';
    final status = filterValuesOf(tagId, 'st').firstOrNull;
    final body = await _get('category', {
      'category': category,
      'type': types,
      'sort': sort,
      'status': status,
      'page': page,
    });
    final items = body['data'] is List ? body['data'] as List : const [];
    final pages = (body['pages'] as num?)?.toInt() ?? page;
    return _page(items, page, items.isEmpty ? 20 : items.length, page < pages);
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
    // 章节是必需的；书的信息（封面、主播）取不到时不影响收听，用书 id 顶替。
    final albumFuture = tyRequest('album/$albumId').then<Map<String, dynamic>?>((v) => v, onError: (Object _) => null);
    final chaptersBody = await tyRequest('chapters/$albumId', timeout: 60000);
    final album = await albumFuture ?? const <String, dynamic>{};
    final book = {...album, 'id': album['id'] ?? albumId};
    final chapters = chaptersBody['chapters'] is List ? chaptersBody['chapters'] as List : const [];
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
