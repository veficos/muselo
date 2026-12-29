import '../response_values.dart';

import '../../../utils/common.dart' show sortInsert, similar, arrPush;
import '../../../utils/index.dart' show deduplicationList, toNewMusicInfo;
import 'state.dart';

/// 单个平台的歌曲搜索结果：`{list: 旧格式歌曲[], allPage, limit, total, source}`。
typedef SearchResult = Map<String, dynamic>;

List<Map<String, dynamic>> _mapList(dynamic value) =>
    (value as List).cast<Map<String, dynamic>>();

/// 按「歌名 歌手」与关键词的相似度从高到低重新排序。
List<Map<String, dynamic>> _handleSortList(
  List<Map<String, dynamic>> list,
  String keyword,
) {
  final arr = <({num num, Map<String, dynamic> data})>[];
  for (final item in list) {
    sortInsert(arr, (
      num: similar(
        keyword,
        '${searchString(searchRead(item, 'name'))} ${searchString(searchRead(item, 'singer'))}',
      ),
      data: item,
    ));
  }
  return arr.map((item) => item.data).toList().reversed.toList();
}

/// 写入「全部」的一页聚合结果：合并仍有第 [page] 页的各平台结果并按相似度排序、去重。
/// 总页数、总数取各平台最大值；非首页且无总数或无数据时把总数视为 limit × page。
List<Map<String, dynamic>> _setLists(
  List<SearchResult> results,
  int page,
  String text,
) {
  final pages = <dynamic>[];
  final totals = <dynamic>[];
  num limit = 0;
  var list = <Map<String, dynamic>>[];
  for (final source in results) {
    final allPage = searchRead(source, 'allPage');
    limit = searchMax([searchRead(source, 'limit'), limit]);
    if (searchNumber(allPage) < page) continue;
    arrPush(list, _mapList(source['list']));
    pages.add(allPage);
    totals.add(searchRead(source, 'total'));
  }
  list = _handleSortList(list.map((s) => toNewMusicInfo(s)).toList(), text);
  final listInfo = searchMusicState.listInfos['all']!;
  listInfo.maxPage = searchMax([0, ...pages]);
  final total = searchMax([0, ...totals]);
  if (page == 1 || (searchTruthy(total) && list.isNotEmpty)) {
    listInfo.total = total;
  } else {
    listInfo.total = limit.toDouble() * page;
  }
  listInfo.page = page;
  listInfo.list = deduplicationList(
    page > 1 ? [...listInfo.list, ...list] : list,
  );
  searchMusicState.source = 'all';

  return listInfo.list;
}

/// 写入单个平台的一页结果（第 1 页替换，之后追加并去重）。
List<Map<String, dynamic>> _setList(SearchResult datas, int page, String text) {
  final source = searchString(searchRead(datas, 'source'));
  final listInfo = searchMusicState.listInfos[source]!;
  final rawList = _mapList(datas['list']);
  final list = rawList.map((s) => toNewMusicInfo(s)).toList();
  listInfo.list = deduplicationList(
    page == 1 ? list : [...listInfo.list, ...list],
  );
  final total = searchRead(datas, 'total');
  if (page == 1 || (searchTruthy(total) && rawList.isNotEmpty)) {
    listInfo.total = total;
  } else {
    listInfo.total = searchNumber(searchRead(datas, 'limit')).toDouble() * page;
  }
  listInfo.maxPage = searchRead(datas, 'allPage');
  listInfo.page = page;
  listInfo.limit = searchRead(datas, 'limit');
  searchMusicState.source = source;

  return listInfo.list;
}

/// 歌曲搜索状态的修改入口。
class SearchMusicActions {
  void setSource(Source source) {
    searchMusicState.source = source;
    searchMusicState.notify();
  }

  void setSearchText(String searchText) {
    searchMusicState.searchText = searchText;
    searchMusicState.notify();
  }

  /// 写入搜索结果并通知监听者，返回该来源当前的完整列表。
  /// [result] 是单个 [SearchResult]（单平台）或 `List<SearchResult>`（「全部」聚合）。
  List<Map<String, dynamic>> setListInfo(
    dynamic result,
    int page,
    String text,
  ) {
    final List<Map<String, dynamic>> r;
    if (result is List) {
      r = _setLists(result.cast<Map<String, dynamic>>(), page, text);
    } else {
      r = _setList(result as Map<String, dynamic>, page, text);
    }
    searchMusicState.notify();
    return r;
  }

  /// 清空某个来源的结果与分页信息。
  void clearListInfo(Source sourceId) {
    final listInfo = searchMusicState.listInfos[sourceId]!;
    listInfo.list = [];
    listInfo.page = 0;
    listInfo.maxPage = 0;
    listInfo.total = 0;
    searchMusicState.notify();
  }
}

final searchMusicActions = SearchMusicActions();
