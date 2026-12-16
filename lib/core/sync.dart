import 'dart:async';

import '../event/app_event.dart';
import '../navigation/navigation.dart' show dismissOverlay, onModalDismissed, showSyncModeModal;
import '../store/sync/action.dart' as sync_actions;
import '../store/sync/state.dart';

export '../store/sync/state.dart' show SyncStatus;

typedef RemoveListener = void Function();
RemoveListener? _removeEvent;

void setSyncStatus(SyncStatus status) {
  sync_actions.setStatus(status);
}

void setSyncMessage(String message) {
  sync_actions.setMessage(message);
}

void setSyncModeComponentId(String id) {
  sync_actions.setSyncModeComponentId(id);
}

void _closeSyncModeModal() {
  if (syncState.syncModeComponentId.isNotEmpty) {
    unawaited(dismissOverlay(syncState.syncModeComponentId));
    sync_actions.setSyncModeComponentId('');
  }
}

/// 显示局域网同步的同步模式选择弹窗并等待用户选择
/// type: 'list' | 'dislike'；返回所选 mode（如 'merge_local_remote' / 'overwrite_remote_local_full' / 'cancel'）
/// 弹窗关闭（未选择）时以 Exception('cancel') 结束
Future<String> selectSyncMode(dynamic serverName, String type) {
  final completer = Completer<String>();
  removeSyncModeEvent();
  sync_actions.setServerInfo(serverName, type);
  showSyncModeModal();

  RemoveListener? removeListener;
  late void Function(dynamic) handleSelectMode;

  void removeListeners() {
    removeListener?.call();
    removeListener = null;
    _removeEvent = null;
    appEvent.off('selectSyncMode', handleSelectMode);
  }

  handleSelectMode = (dynamic modeInfo) {
    removeListeners();
    _closeSyncModeModal();
    final mode = modeInfo is Map ? modeInfo['mode'].toString() : modeInfo.toString();
    if (!completer.isCompleted) completer.complete(mode);
  };

  _removeEvent = () {
    removeListeners();
    if (!completer.isCompleted) completer.completeError(Exception('cancel'));
  };

  appEvent.on('selectSyncMode', handleSelectMode);

  removeListener = onModalDismissed(syncState.syncModeComponentId, () {
    sync_actions.setSyncModeComponentId('');
    _removeEvent?.call();
  });
  return completer.future;
}

void removeSyncModeEvent() {
  if (_removeEvent == null) return;
  _removeEvent!();
  _removeEvent = null;
  _closeSyncModeModal();
}
