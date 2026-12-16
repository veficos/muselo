import '../../event/state_event.dart';
import 'state.dart';
import '../../utils/legacy_string.dart' show legacyString;

void setUserLists(List<Map<String, dynamic>> userList) {
  listState.userList = userList;
  listState.allList = [listState.defaultList, listState.loveList, ...listState.userList];
  stateEvent.mylistUpdated(listState.allList);
}

void setActiveList(dynamic activeListId) {
  listState.activeListId = activeListId;
  stateEvent.mylistToggled(activeListId);
}

void setTempListMeta(Map<String, dynamic> meta) {
  listState.tempListMeta = meta;
}

void setFetchingListStatus(dynamic id, bool status) {
  listState.fetchingListStatus[legacyString(id)] = status;
  stateEvent.fetchingListStatusUpdated({...listState.fetchingListStatus});
}
