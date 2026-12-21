import '../store/songlist/action.dart';
import '../store/songlist/state.dart' hide ListInfo, ListDetailInfo;
import '../store/songlist/state.dart' as st show ListInfo, ListDetailInfo;
import '../utils/index.dart' show deduplicationList, toNewMusicInfo;
import 'album.dart' show getAlbumListDetail, isAlbumListId;
import 'singer.dart' show getSingerListDetail, isSingerListId;
import '../utils/music_sdk/index.dart' show musicSdk;
import '../config/legacy_values.dart' show legacyNumber;
import '../utils/legacy_undefined.dart';

export '../store/songlist/state.dart' show songlistState, SortInfo, TagInfo, ListInfoItem;

/// 歌单列表数据（musicSdk songList.getList 返回）：{list, total, page, limit, source}
typedef ListInfo = Map<String, dynamic>;

/// 歌单详情数据：{list(新格式), page, limit, total, source, info}
typedef ListDetailInfo = Map<String, dynamic>;

class _DetailPageCache {
  final ListDetailInfo data;
  final int sourcePage;
  _DetailPageCache(this.data, this.sourcePage);
}

typedef _LimitDetailCache = Map<String, Object>;

final Map<String, Object> _cache = {};
const _listLoadLimit = 30;

num _ceil(num value) => value.isFinite ? value.ceil() : value;

/// 获取标签列表
Future<TagInfo> getTags(String source) async {
  final tags = songlistState.tags[source];
  if (tags != null) return tags;
  final api = musicSdk[source]?.songList;
  if (api == null) throw Exception('source not found: $source');
  final info = await api.getTags();
  songlistActions.setTags(info, source);
  return info;
}

/// 设置列表加载前的基本信息（用于加载失败后的重新加载）
void setListInfo(String source, String tagId, String sortId) {
  clearList();
  songlistActions.setListInfo(source, tagId, sortId);
}

/// 设置列表信息
st.ListInfo setList(ListInfo result, String tagId, String sortId, int page) {
  return songlistActions.setList(result, tagId, sortId, page);
}

void clearList() {
  songlistActions.clearList();
}

/// 获取歌单列表
/// [source] 歌单源 [tabId] 类型id [sortId] 排序 [page] 页数 [isRefresh] 是否跳过缓存
Future<ListInfo> getList(String source, String tabId, String sortId, int page, [bool isRefresh = false]) async {
  final pageKey = 'slist__${source}__${sortId}__${tabId}__$page';

  final listCache = _cache[pageKey];
  if (listCache != null) {
    if (isRefresh) {
      _cache.remove(pageKey);
    } else {
      return listCache as ListInfo;
    }
  }

  final api = musicSdk[source]?.songList;
  if (api == null) throw Exception('source not found: $source');
  final result = await api.getList(sortId, tabId, page);
  _cache[pageKey] = result;
  return result;
}

/// 获取歌单详情内单页分页歌曲（用于在本地控制每页大小）
Future<dynamic> _getListDetailLimit(String source, String id, int page) async {
  final listKey = 'sdetail__${source}__$id';
  final prevPageKey = 'sdetail__${source}__${id}__${page - 1}';
  final tempListKey = 'sdetail__${source}__${id}__temp';

  var listCache = _cache[listKey] as _LimitDetailCache?;
  if (listCache == null) _cache[listKey] = listCache = <String, Object>{};
  var sourcePage = 0;
  {
    final prevPageData = listCache[prevPageKey];
    if (prevPageData is _DetailPageCache) sourcePage = prevPageData.sourcePage;
  }

  final Map<String, dynamic> result;
  if (isSingerListId(id)) {
    // 歌手页：歌单 id 是 singer__<歌手名>，歌曲来自平台的歌手接口。
    result = await getSingerListDetail(source, id, sourcePage + 1);
  } else if (isAlbumListId(id)) {
    // 专辑页：歌单 id 是 album__<albumId>，歌曲来自平台的专辑接口。
    result = await getAlbumListDetail(source, id, sourcePage + 1);
  } else {
    final api = musicSdk[source]?.songList;
    if (api == null) throw Exception('source not found');
    result = await api.getListDetail(id, sourcePage + 1);
  }
  if (!identical(listCache, _cache[listKey])) return legacyUndefined;
  final resultList = deduplicationList((result['list'] as List).map((m) => toNewMusicInfo(m as Map<String, dynamic>)).toList());
  result['list'] = resultList;
  final total = legacyNumber(legacyProperty(result, 'total'));
  final limit = legacyNumber(legacyProperty(result, 'limit'));
  var p = page;
  final tempList = listCache[tempListKey];
  if (tempList is List<Map<String, dynamic>>) {
    listCache.remove(tempListKey);
    final n = (_listLoadLimit - tempList.length).clamp(0, resultList.length);
    final part = resultList.sublist(0, n);
    resultList.removeRange(0, n);
    listCache['sdetail__${source}__${id}__$p'] = _DetailPageCache({
      ...result,
      'list': [...tempList, ...part],
      'page': p,
      'limit': _listLoadLimit,
    }, sourcePage);
    p++;
  }
  sourcePage++;
  do {
    final n = _listLoadLimit.clamp(0, resultList.length);
    if (resultList.length < _listLoadLimit && sourcePage < _ceil(total / limit)) {
      listCache[tempListKey] = resultList.sublist(0, n);
      resultList.removeRange(0, n);
      break;
    }
    final part = resultList.sublist(0, n);
    resultList.removeRange(0, n);
    listCache['sdetail__${source}__${id}__$p'] = _DetailPageCache({
      ...result,
      'list': part,
      'page': p,
      'limit': _listLoadLimit,
    }, sourcePage);
    p++;
  } while (resultList.isNotEmpty);
  final pageCache = listCache['sdetail__${source}__${id}__$page'];
  if (pageCache is! _DetailPageCache) throw StateError('list page not found');
  return pageCache.data;
}

/// 设置歌单详情加载前的基本信息（用于加载失败后的重新加载）
void setListDetailInfo(String source, String id) {
  clearListDetail();
  songlistActions.setListDetailInfo(source, id);
}

st.ListDetailInfo setListDetail(ListDetailInfo result, String id, int page) {
  return songlistActions.setListDetail(result, id, page);
}

void clearListDetail() {
  songlistActions.clearListDetail();
}

/// 获取歌单内单页歌曲
Future<dynamic> getListDetail(String id, String source, int page, [bool isRefresh = false]) async {
  final listKey = 'sdetail__${source}__$id';
  final pageKey = 'sdetail__${source}__${id}__$page';

  var listCache = _cache[listKey] as _LimitDetailCache?;
  if (listCache == null || isRefresh) {
    _cache[listKey] = listCache = <String, Object>{};
  }

  final pageCache = listCache[pageKey];
  if (pageCache is _DetailPageCache) return pageCache.data;

  return _getListDetailLimit(source, id, page);
}

/// 获取歌单内全部歌曲
Future<List<Map<String, dynamic>>> getListDetailAll(String source, String id, [bool isRefresh = false]) async {
  final listKey = 'sdetail__${source}__$id';
  var listCache = _cache[listKey] as _LimitDetailCache?;
  if (listCache == null || isRefresh) {
    _cache[listKey] = listCache = <String, Object>{};
  }
  final lc = listCache;

  Future<dynamic> loadData(int page) async {
    final pageKey = 'sdetail__${source}__${id}__$page';
    final pageCache = lc[pageKey];
    if (pageCache is _DetailPageCache) return pageCache.data;
    return _getListDetailLimit(source, id, page);
  }

  List<Map<String, dynamic>> listOf(ListDetailInfo r) => (r['list'] as List).cast<Map<String, dynamic>>();

  final result = await loadData(1);
  final total = legacyNumber(legacyProperty(result, 'total'));
  final limit = legacyNumber(legacyProperty(result, 'limit'));
  List<Map<String, dynamic>> list;
  if (total <= limit) {
    list = listOf(result);
  } else {
    final maxPage = _ceil(total / limit);
    Future<List<Map<String, dynamic>>> loadDetail([int loadPage = 2]) async {
      if (loadPage == maxPage) return listOf(await loadData(loadPage));
      final result1 = await loadData(loadPage);
      final result2 = await loadDetail(++loadPage);
      return [...listOf(result1), ...result2];
    }

    list = [...listOf(result), ...await loadDetail()];
  }
  return deduplicationList(list);
}
