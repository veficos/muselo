import '../../utils/legacy_string.dart';
import '../../utils/legacy_undefined.dart';
import 'event.dart';
import 'state.dart';

/// [kind] 为 `audio` / `platform` 时设置该类脚本 [id] 的状态。
void setStatus(dynamic status, dynamic message, [String kind = 'music', String? id]) {
  final target = state.statusOf(kind, id);
  target.status = status;
  target.message = message;

  event.status_changed(UserApiStatus(status: status, message: message), kind, id);
}

/// [kind] 类脚本全部重新加载前清空旧状态。
void clearScriptStatuses(String kind) {
  state.scriptStatuses[kind]?.clear();
  event.status_changed(UserApiStatus(), kind);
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
