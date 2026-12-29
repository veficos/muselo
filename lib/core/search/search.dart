import '../../config/legacy_values.dart';
import '../../store/search/action.dart';
import '../../store/search/state.dart';
import '../../store/setting/state.dart';
import '../../utils/data.dart' as data show getSearchHistory, saveSearchHistory;

export '../../store/search/state.dart' show searchState;

// 搜索框状态：搜索词、联想词与搜索历史。

/// 设置搜索词。
void setSearchText(dynamic text) {
  searchActions.setSearchText(text);
}

/// 记录联想词所属的搜索词与来源。
void setTipListInfo(dynamic text, String source) {
  searchActions.setTipListInfo(text, source);
}

/// 设置联想词列表。
void setTipList(List<dynamic> list) {
  searchActions.setTipList(list);
}

/// 取搜索历史，内存为空时从存储加载。
Future<List<String>> getSearchHistory() async {
  if (searchState.historyList.isEmpty) searchActions.setHistoryWord(await data.getSearchHistory());
  return searchState.historyList;
}

/// 记录一条搜索历史并保存；未开启「显示搜索历史」或词为空时不记录。
Future<void> addHistoryWord(dynamic word) async {
  if (!legacyTruthy(settingState.setting['search.isShowHistorySearch']) || !legacyTruthy(word)) return;
  if (searchState.historyList.isEmpty) searchActions.setHistoryWord(await data.getSearchHistory());
  final list = searchActions.addHistoryWord(word);
  if (list == null) return;
  data.saveSearchHistory(list);
}

/// 删除第 [index] 条搜索历史并保存。
void removeHistoryWord(int index) {
  final list = searchActions.removeHistoryWord(index);
  data.saveSearchHistory(list);
}

/// 清空搜索历史并保存。
void clearHistoryList() {
  final list = searchActions.clearHistoryList();
  data.saveSearchHistory(list);
}
