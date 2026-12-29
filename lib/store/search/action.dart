import 'state.dart';

/// 搜索页通用状态（搜索词、联想词、搜索历史）的修改入口，每次修改后通知监听者。
class SearchActions {
  void setSearchText(dynamic text) {
    searchState.searchText = text;
    searchState.notify();
  }

  void setTipListInfo(dynamic keyword, String source) {
    searchState.tipListInfo.text = keyword;
    searchState.tipListInfo.source = source;
    searchState.notify();
  }

  void setTipList(List<dynamic> list) {
    searchState.tipListInfo.list = list;
    searchState.notify();
  }

  void setHistoryWord(List<String> list) {
    searchState.historyList = list;
    searchState.notify();
  }

  /// 把 [word] 移到搜索历史首位（最多保留 15 条），返回新列表副本；已在首位时不改动并返回 null。
  List<String>? addHistoryWord(String word) {
    final historyList = searchState.historyList;
    final index = historyList.indexOf(word);
    if (index == 0) return null;
    if (index > -1) historyList.removeAt(index);
    if (historyList.length >= 15) historyList.removeRange(14, historyList.length);
    historyList.insert(0, word);
    searchState.notify();
    return [...historyList];
  }

  /// 删除一条搜索历史，返回新列表副本。
  List<String> removeHistoryWord(int index) {
    searchState.historyList.removeAt(index);
    searchState.notify();
    return [...searchState.historyList];
  }

  /// 清空搜索历史。
  List<String> clearHistoryList() {
    searchState.historyList = [];
    searchState.notify();
    return searchState.historyList;
  }
}

final searchActions = SearchActions();
