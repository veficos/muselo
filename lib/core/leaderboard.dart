import '../store/leaderboard/action.dart';
import '../store/leaderboard/state.dart' hide ListDetailInfo;
import '../store/leaderboard/state.dart' as st show ListDetailInfo;
import '../utils/index.dart' show deduplicationList, toNewMusicInfo;
import '../utils/data.dart' show getLeaderboardSetting, saveLeaderboardSetting;
import '../utils/music_sdk/index.dart' show musicSdk, waitPlatformSources;

export '../store/leaderboard/state.dart' show leaderboardState, Board, BoardItem;

/// 排行榜单页数据：`{total, list(新格式歌曲), limit, page, source}`。
typedef ListDetailInfo = Map<String, dynamic>;

/// 在加载歌曲前先设置排行榜详情的基本信息并清空旧数据。[id] 形如 `{source}__{bangId}`。
void setListDetailInfo(String id) {
  clearListDetail();
  final source = id.split('__')[0];
  leaderboardActions.setListDetailInfo(source, id);
}

/// 把加载到的一页写入排行榜详情 store。
st.ListDetailInfo setListDetail(ListDetailInfo result, String id, int page) {
  return leaderboardActions.setListDetail(result, id, page);
}

void clearListDetail() {
  leaderboardActions.clearListDetail();
}

/// 本地分页后的一页数据，以及它对应的平台接口页码（用于继续加载下一页）。
class _PageCache {
  final ListDetailInfo data;
  final int sourcePage;
  _PageCache(this.data, this.sourcePage);
}

typedef _CacheValue = Map<String, Object>;

/// 每个榜单一份缓存：`{source}__{bangId}__{page}` → [_PageCache]，`..__temp` → 未凑满一页的剩余歌曲。
final Map<String, _CacheValue> _cache = {};

/// 本地每页歌曲数，与平台接口自身的分页大小无关。
const _listLoadLimit = 30;

int _int(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.isFinite ? v.toInt() : 0;
  return num.tryParse(v?.toString() ?? '')?.toInt() ?? 0;
}

(String, String) _splitId(String id) {
  final arr = id.split('__');
  return (arr[0], arr.length > 1 ? arr[1] : '');
}

/// 本次启动后是否已打开过排行榜页。
bool _leaderboardOpened = false;

/// 决定打开排行榜页时使用的平台与榜单（会先等平台源初始化完）。
///
/// - 每次启动后第一次打开用第一个平台；保存的恰好是它时沿用保存的榜单；
/// - 之后再打开沿用本次切换过的平台；
/// - 保存的平台已没有平台源提供时，改用第一个可用平台的第一个榜单。
///
/// 没有可用平台时返回 null。保存的榜单已不在榜单列表里时，由页面改用第一个榜单。
Future<({String source, String boardId})?> resolveLeaderboardSetting() async {
  await waitPlatformSources();
  final setting = await getLeaderboardSetting();
  final sources = leaderboardState.sources;
  if (sources.isEmpty) return null;
  final saved = setting['source']?.toString() ?? '';
  final launch = !_leaderboardOpened;
  _leaderboardOpened = true;
  if (sources.contains(saved) && (!launch || saved == sources.first)) {
    return (source: saved, boardId: setting['boardId']?.toString() ?? '');
  }
  final source = sources.first;
  // 取榜单列表失败（如网络问题）时 boardId 为空，页面会再取一次并显示加载失败/重试，而不是整页空白
  final boards = await getBoardsList(source).catchError((Object _) => <BoardItem>[]);
  final boardId = boards.isEmpty ? '' : boards.first['id'].toString();
  // 保存下来：本次启动内再打开（切换标签页时页面会重建）沿用这个平台，而不是回到旧的保存值
  await saveLeaderboardSetting({'source': source, 'boardId': boardId});
  return (source: source, boardId: boardId);
}

/// 获取平台的榜单列表（每项含 id、name、bangid），已加载过的直接取 store。
Future<List<BoardItem>> getBoardsList(String source) async {
  final b = leaderboardState.boards[source];
  if (b != null) return (b['list'] as List).cast<BoardItem>();
  final api = musicSdk[source]?.leaderboard;
  if (api == null) throw Exception('source not found: $source');
  final board = await api.getBoards();
  leaderboardActions.setBoard(board, source);
  return (leaderboardState.boards[source]!['list'] as List).cast<BoardItem>();
}

/// 从平台接口取下一页，并按 [_listLoadLimit] 重新切成本地页写入缓存，返回第 [page] 页。
///
/// 平台页不够凑满一本地页的剩余歌曲暂存为 temp，下次加载时补到下一页开头。
Future<ListDetailInfo> _getListLimit(String source, String bangId, int page) async {
  final listKey = '${source}__$bangId';
  final prevPageKey = '${source}__${bangId}__${page - 1}';
  final tempListKey = '${source}__${bangId}__temp';

  var listCache = _cache[listKey];
  if (listCache == null) _cache[listKey] = listCache = <String, Object>{};
  var sourcePage = 0;
  {
    final prevPageData = listCache[prevPageKey];
    if (prevPageData is _PageCache) sourcePage = prevPageData.sourcePage;
  }

  final api = musicSdk[source]?.leaderboard;
  if (api == null) throw Exception('source not found');
  final result = Map<String, dynamic>.from(await api.getList(bangId, sourcePage + 1));
  // 请求期间缓存被刷新（isRefresh）则丢弃这次结果
  if (!identical(listCache, _cache[listKey])) throw StateError('list cache expired');
  final resultList = deduplicationList((result['list'] as List).map((m) => toNewMusicInfo(Map<String, dynamic>.from(m as Map))).toList());
  result['list'] = resultList;
  final total = _int(result['total']);
  final limit = _int(result['limit']);
  var p = page;
  final tempList = listCache[tempListKey];
  if (tempList is List<Map<String, dynamic>>) {
    listCache.remove(tempListKey);
    final n = (_listLoadLimit - tempList.length).clamp(0, resultList.length);
    final part = resultList.sublist(0, n);
    resultList.removeRange(0, n);
    listCache['${source}__${bangId}__$p'] = _PageCache({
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
    if (resultList.length < _listLoadLimit && sourcePage < (limit == 0 ? 0 : (total / limit).ceil())) {
      listCache[tempListKey] = resultList.sublist(0, n);
      resultList.removeRange(0, n);
      break;
    }
    final part = resultList.sublist(0, n);
    resultList.removeRange(0, n);
    listCache['${source}__${bangId}__$p'] = _PageCache({
      ...result,
      'list': part,
      'page': p,
      'limit': _listLoadLimit,
    }, sourcePage);
    p++;
  } while (resultList.isNotEmpty);
  final pageCache = listCache['${source}__${bangId}__$page'];
  if (pageCache is! _PageCache) throw StateError('list page not found');
  return pageCache.data;
}

/// 获取排行榜第 [page] 页歌曲。[id] 形如 `{source}__{bangId}`；[isRefresh] 为 true 时清空该榜单缓存重新加载。
Future<ListDetailInfo> getListDetail(String id, int page, [bool isRefresh = false]) async {
  final (source, bangId) = _splitId(id);
  final listKey = '${source}__$bangId';
  final pageKey = '${source}__${bangId}__$page';

  var listCache = _cache[listKey];
  if (listCache == null || isRefresh) {
    _cache[listKey] = listCache = <String, Object>{};
  }

  final pageCache = listCache[pageKey];
  if (pageCache is _PageCache) return pageCache.data;

  return _getListLimit(source, bangId, page);
}

/// 依次加载并返回排行榜的全部歌曲（去重）。[id] 形如 `{source}__{bangId}`；[isRefresh] 为 true 时跳过缓存。
Future<List<Map<String, dynamic>>> getListDetailAll(String id, [bool isRefresh = false]) async {
  final (source, bangId) = _splitId(id);
  final listKey = '${source}__$bangId';
  var listCache = _cache[listKey];
  if (listCache == null || isRefresh) {
    _cache[listKey] = listCache = <String, Object>{};
  }
  final lc = listCache;

  Future<ListDetailInfo> loadData(int page) async {
    final pageKey = '${source}__${bangId}__$page';
    final pageCache = lc[pageKey];
    if (pageCache is _PageCache) return pageCache.data;
    return _getListLimit(source, bangId, page);
  }

  List<Map<String, dynamic>> listOf(ListDetailInfo r) => (r['list'] as List).cast<Map<String, dynamic>>();

  final result = await loadData(1);
  final total = _int(result['total']);
  final limit = _int(result['limit']);
  List<Map<String, dynamic>> list;
  if (total <= limit) {
    list = listOf(result);
  } else {
    final maxPage = (total / limit).ceil();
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
