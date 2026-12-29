import '../../event/state_event.dart';
import 'state.dart';

/// 更新同步状态并广播 `syncStatusUpdated`（事件携带副本）。
void setStatus(SyncStatus info) {
  state.status.status = info.status;
  state.status.message = info.message;
  stateEvent.syncStatusUpdated(state.status.copy());
}

/// 只更新同步状态的提示文案并广播。
void setMessage(String message) {
  state.status.message = message;
  stateEvent.syncStatusUpdated(state.status.copy());
}

/// 记录当前同步服务器名与同步类型；[type] 取 'list' 或 'dislike'。
void setServerInfo(dynamic name, String type) {
  state.serverName = name;
  state.type = type;
}

void setSyncModeComponentId(String id) {
  state.syncModeComponentId = id;
}
