import '../../utils/legacy_string.dart';
import '../../utils/legacy_undefined.dart';
import 'event.dart';
import 'state.dart';

/// 设置脚本初始化状态并广播：[kind] 为 'music' 时是音乐源，`audio` / `platform` 时是该类脚本 [id] 的状态。
void setStatus(dynamic status, dynamic message, [String kind = 'music', String? id]) {
  final target = state.statusOf(kind, id);
  target.status = status;
  target.message = message;

  event.status_changed(UserApiStatus(status: status, message: message), kind, id);
}

/// 清空 [kind] 类脚本的全部状态；在该类脚本整体重新加载前调用。
void clearScriptStatuses(String kind) {
  state.scriptStatuses[kind]?.clear();
  event.status_changed(UserApiStatus(), kind);
}

/// 替换自定义源列表并广播 `list_changed`。
void setUserApiList(List<Map<String, dynamic>> list) {
  state.list = list;

  event.list_changed([...list]);
}

void addUserApi(Map<String, dynamic> info) {
  state.list.add(info);

  event.list_changed([...state.list]);
}

/// 设置源 [id] 是否允许弹出更新提醒；替换为新 Map 以便监听方感知变化。
void setUserApiAllowShowUpdateAlert(String id, bool enable) {
  final targetIndex = state.list.indexWhere((api) => legacyJsonEqual(legacyProperty(api, 'id'), id));
  if (targetIndex < 0) return;
  state.list[targetIndex]['allowShowUpdateAlert'] = enable;
  state.list[targetIndex] = {...state.list[targetIndex]};

  event.list_changed([...state.list]);
}
