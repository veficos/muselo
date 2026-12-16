import '../../config/legacy_values.dart';
import '../../store/search/action.dart';
import '../../store/search/state.dart';
import '../../store/setting/state.dart';
import '../../utils/data.dart' as data show getSearchHistory, saveSearchHistory;

export '../../store/search/state.dart' show searchState;

void setSearchText(dynamic text) {
  searchActions.setSearchText(text);
}

void setTipListInfo(dynamic text, String source) {
  searchActions.setTipListInfo(text, source);
}

void setTipList(List<dynamic> list) {
  searchActions.setTipList(list);
}

Future<List<String>> getSearchHistory() async {
  if (searchState.historyList.isEmpty) searchActions.setHistoryWord(await data.getSearchHistory());
  return searchState.historyList;
}

Future<void> addHistoryWord(dynamic word) async {
  if (!legacyTruthy(settingState.setting['search.isShowHistorySearch']) || !legacyTruthy(word)) return;
  if (searchState.historyList.isEmpty) searchActions.setHistoryWord(await data.getSearchHistory());
  final list = searchActions.addHistoryWord(word);
  if (list == null) return;
  data.saveSearchHistory(list);
}

void removeHistoryWord(int index) {
  final list = searchActions.removeHistoryWord(index);
  data.saveSearchHistory(list);
}

void clearHistoryList() {
  final list = searchActions.clearHistoryList();
  data.saveSearchHistory(list);
}
