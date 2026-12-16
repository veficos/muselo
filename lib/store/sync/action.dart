import '../../event/state_event.dart';
import 'state.dart';

void setStatus(SyncStatus info) {
  state.status.status = info.status;
  state.status.message = info.message;
  stateEvent.syncStatusUpdated(state.status.copy());
}

void setMessage(String message) {
  state.status.message = message;
  stateEvent.syncStatusUpdated(state.status.copy());
}

/// type: 'list' | 'dislike'
void setServerInfo(dynamic name, String type) {
  state.serverName = name;
  state.type = type;
}

void setSyncModeComponentId(String id) {
  state.syncModeComponentId = id;
}
