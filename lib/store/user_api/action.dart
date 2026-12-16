import '../../utils/legacy_string.dart';
import '../../utils/legacy_undefined.dart';
import 'event.dart';
import 'state.dart';

void setStatus(dynamic status, dynamic message) {
  state.status.status = status;
  state.status.message = message;

  event.status_changed(UserApiStatus(status: status, message: message));
}

void setUserApiList(List<Map<String, dynamic>> list) {
  state.list = list;

  event.list_changed([...list]);
}

void addUserApi(Map<String, dynamic> info) {
  state.list.add(info);

  event.list_changed([...state.list]);
}

void setUserApiAllowShowUpdateAlert(String id, bool enable) {
  final targetIndex = state.list.indexWhere((api) => legacyJsonEqual(legacyProperty(api, 'id'), id));
  if (targetIndex < 0) return;
  state.list[targetIndex]['allowShowUpdateAlert'] = enable;
  state.list[targetIndex] = {...state.list[targetIndex]};

  event.list_changed([...state.list]);
}
