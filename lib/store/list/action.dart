import '../../event/state_event.dart';
import 'state.dart';
import '../../utils/legacy_string.dart' show legacyString;

/// 替换用户自建列表，重建 allList（播放列表、我的收藏在前）并广播 mylistUpdated。
void setUserLists(List<Map<String, dynamic>> userList) {
  listState.userList = userList;
  listState.allList = [listState.defaultList, listState.loveList, ...listState.userList];
  stateEvent.mylistUpdated(listState.allList);
}

/// 切换收藏页当前打开的列表并广播 mylistToggled。
void setActiveList(dynamic activeListId) {
  listState.activeListId = activeListId;
  stateEvent.mylistToggled(activeListId);
}

void setTempListMeta(Map<String, dynamic> meta) {
  listState.tempListMeta = meta;
}

/// 记录某个列表是否正在加载内容（如本地文件夹列表、网盘列表刷新中），并广播状态表副本。
void setFetchingListStatus(dynamic id, bool status) {
  listState.fetchingListStatus[legacyString(id)] = status;
  stateEvent.fetchingListStatusUpdated({...listState.fetchingListStatus});
}
