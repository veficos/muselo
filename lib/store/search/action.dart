import 'state.dart';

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

  /// 返回新的历史列表；若该词已在首位则返回 null（对应 JS 返回 undefined）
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

  List<String> removeHistoryWord(int index) {
    searchState.historyList.removeAt(index);
    searchState.notify();
    return [...searchState.historyList];
  }

  List<String> clearHistoryList() {
    searchState.historyList = [];
    searchState.notify();
    return searchState.historyList;
  }
}

final searchActions = SearchActions();
