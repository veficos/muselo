import '../store/songlist/action.dart';
import '../store/songlist/state.dart' hide ListInfo, ListDetailInfo;
import '../store/songlist/state.dart' as st show ListInfo, ListDetailInfo;
import '../utils/index.dart' show deduplicationList, toNewMusicInfo;
import 'album.dart' show getAlbumListDetail, isAlbumListId;
import 'singer.dart' show getSingerListDetail, isSingerListId;
import '../utils/music_sdk/index.dart' show musicSdk;
import '../config/legacy_values.dart' show legacyNumber;
import '../utils/legacy_undefined.dart';

// 歌单广场：标签、歌单列表与歌单详情的加载和内存缓存。歌单详情按固定每页条数在本地重新分页，与平台的分页大小无关。

export '../store/songlist/state.dart' show songlistState, SortInfo, TagInfo, ListInfoItem;

/// 歌单列表数据（musicSdk songList.getList 的返回）：`{list, total, page, limit, source}`。
typedef ListInfo = Map<String, dynamic>;

/// 歌单详情数据：`{list（新格式歌曲）, page, limit, total, source, info}`。
typedef ListDetailInfo = Map<String, dynamic>;

/// 本地分页后的一页详情，[sourcePage] 记录凑齐这页时已读到平台的第几页。
class _DetailPageCache {
  final ListDetailInfo data;
  final int sourcePage;
  _DetailPageCache(this.data, this.sourcePage);
}

/// 单个歌单的分页缓存：页 key → [_DetailPageCache]，`__temp` key 存不足一页的剩余歌曲。
typedef _LimitDetailCache = Map<String, Object>;

final Map<String, Object> _cache = {};
/// 歌单详情本地分页的每页条数。
const _listLoadLimit = 30;

num _ceil(num value) => value.isFinite ? value.ceil() : value;

/// 获取某平台的歌单标签，已加载过则直接返回。
Future<TagInfo> getTags(String source) async {
  final tags = songlistState.tags[source];
  if (tags != null) return tags;
  final api = musicSdk[source]?.songList;
  if (api == null) throw Exception('source not found: $source');
  final info = await api.getTags();
  songlistActions.setTags(info, source);
  return info;
}

/// 加载歌单列表前先记下来源、标签、排序，供加载失败后重试。
void setListInfo(String source, String tagId, String sortId) {
  clearList();
  songlistActions.setListInfo(source, tagId, sortId);
}

/// 把加载到的一页歌单列表写入状态。
st.ListInfo setList(ListInfo result, String tagId, String sortId, int page) {
  return songlistActions.setList(result, tagId, sortId, page);
}

void clearList() {
  songlistActions.clearList();
}

/// 获取歌单列表的一页，结果按 来源+排序+标签+页码 缓存。
///
/// [tabId] 为标签 id；[isRefresh] 为 true 时丢弃缓存重新请求。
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

/// 读取平台的下一页歌曲，按 [_listLoadLimit] 切成本地页写入缓存后返回第 [page] 页。
///
/// 平台的一页凑不满本地一页且平台还有后续页时，剩余歌曲暂存到 `__temp`，与下一次读到的歌曲拼成一页。
/// 请求期间缓存被刷新（歌单缓存对象已替换）时返回 legacyUndefined，丢弃过期结果。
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
    // 歌手页：歌单 id 为 singer__<歌手名>，歌曲来自平台的歌手接口
    result = await getSingerListDetail(source, id, sourcePage + 1);
  } else if (isAlbumListId(id)) {
    // 专辑页：歌单 id 为 album__<albumId>，歌曲来自平台的专辑接口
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

/// 加载歌单详情前先记下来源和歌单 id，供加载失败后重试。
void setListDetailInfo(String source, String id) {
  clearListDetail();
  songlistActions.setListDetailInfo(source, id);
}

/// 把加载到的一页歌单详情写入状态。
st.ListDetailInfo setListDetail(ListDetailInfo result, String id, int page) {
  return songlistActions.setListDetail(result, id, page);
}

void clearListDetail() {
  songlistActions.clearListDetail();
}

/// 获取歌单详情的第 [page] 页（本地分页），[isRefresh] 为 true 时清空该歌单的缓存。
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

/// 逐页加载歌单的全部歌曲并去重，[isRefresh] 为 true 时清空该歌单的缓存。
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
