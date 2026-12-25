import '../response_values.dart';

import '../../../utils/common.dart' show sortInsert, similar;
import 'state.dart';

/// 单个平台的歌单搜索结果：`{list: ListInfoItem[], limit, total, source}`。
typedef SearchResult = Map<String, dynamic>;

List<Map<String, dynamic>> _mapList(dynamic value) =>
    (value as List).cast<Map<String, dynamic>>();

/// 按歌单名与关键词的相似度从高到低重新排序。
List<ListInfoItem> _handleSortList(List<ListInfoItem> list, String keyword) {
  final arr = <({num num, ListInfoItem data})>[];
  for (final item in list) {
    sortInsert(arr, (
      num: similar(keyword, item['name']?.toString() ?? ''),
      data: item,
    ));
  }
  return arr.map((item) => item.data).toList().reversed.toList();
}


/// 写入「全部」的一页聚合结果：合并各平台结果并按相似度排序，同时记录每个平台的总页数（maxPages）。
/// 总数取各平台最大值；非首页且无总数或无数据时把总数视为 limit × page。
List<ListInfoItem> _setLists(
  List<SearchResult> results,
  int page,
  String text,
) {
  final totals = <dynamic>[];
  num limit = 0;
  var list = <ListInfoItem>[];
  for (final source in results) {
    list.addAll(_mapList(source['list']));
    final total = searchRead(source, 'total');
    totals.add(total);
    final id = searchString(searchRead(source, 'source'));
    final sLimit = searchRead(source, 'limit');
    searchSonglistState.maxPages[id] =
        (searchNumber(total) / searchNumber(sLimit)).ceilToDouble();
    limit = searchMax([sLimit, limit]);
  }

  final listInfo = searchSonglistState.listInfos['all']!;
  final total = searchMax([0, ...totals]);
  if (page == 1 || (searchTruthy(total) && list.isNotEmpty)) {
    listInfo.total = total;
  } else {
    listInfo.total = limit.toDouble() * page;
  }
  listInfo.page = page;
  list = _handleSortList(list, text);
  listInfo.list = page > 1 ? [...listInfo.list, ...list] : list;
  searchSonglistState.source = 'all';
  return listInfo.list;
}

/// 写入单个平台的一页结果（第 1 页替换，之后追加）。
List<ListInfoItem> _setList(SearchResult datas, int page, String text) {
  final source = searchString(searchRead(datas, 'source'));
  final listInfo = searchSonglistState.listInfos[source]!;
  final list = _mapList(datas['list']);
  final total = searchRead(datas, 'total');
  listInfo.list = page == 1 ? list : [...listInfo.list, ...list];
  if (page == 1 || (searchTruthy(total) && list.isNotEmpty)) {
    listInfo.total = total;
  } else {
    listInfo.total = searchNumber(searchRead(datas, 'limit')).toDouble() * page;
  }
  listInfo.page = page;
  listInfo.limit = searchRead(datas, 'limit');
  searchSonglistState.source = source;
  return listInfo.list;
}

/// 歌单搜索状态的修改入口。
class SearchSonglistActions {
  void setSource(Source source) {
    searchSonglistState.source = source;
    searchSonglistState.notify();
  }

  void setSearchText(String searchText) {
    searchSonglistState.searchText = searchText;
    searchSonglistState.notify();
  }

  /// 写入搜索结果并通知监听者，返回该来源当前的完整列表。
  /// [result] 是单个 [SearchResult]（单平台）或 `List<SearchResult>`（「全部」聚合）。
  List<ListInfoItem> setListInfo(dynamic result, int page, String text) {
    final List<ListInfoItem> r;
    if (result is List) {
      r = _setLists(result.cast<Map<String, dynamic>>(), page, text);
    } else {
      r = _setList(result as Map<String, dynamic>, page, text);
    }
    searchSonglistState.notify();
    return r;
  }

  /// 清空某个来源的结果并恢复默认分页参数。
  void clearListInfo(Source sourceId) {
    final listInfo = searchSonglistState.listInfos[sourceId]!;
    listInfo.page = 1;
    listInfo.limit = 20;
    listInfo.total = 0;
    listInfo.list = [];
    listInfo.key = null;
    listInfo.tagId = '';
    listInfo.sortId = '';
    searchSonglistState.notify();
  }
}

final searchSonglistActions = SearchSonglistActions();
