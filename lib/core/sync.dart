import 'dart:async';

import '../event/app_event.dart';
import '../navigation/navigation.dart' show dismissOverlay, onModalDismissed, showSyncModeModal;
import '../store/sync/action.dart' as sync_actions;
import '../store/sync/state.dart';

export '../store/sync/state.dart' show SyncStatus;

// 局域网同步的 UI 桥接：把同步状态写入 sync store，并负责弹出、关闭「同步模式」选择弹窗。

typedef RemoveListener = void Function();

/// 取消当前模式选择等待的回调；不为 null 表示有一个 [selectSyncMode] 正在等待用户选择。
RemoveListener? _removeEvent;

/// 更新同步连接状态。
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

/// 弹出局域网同步的模式选择弹窗并等待用户选择。
///
/// [type] 为 `'list'` 或 `'dislike'`；返回所选 mode（如 `'merge_local_remote'`、`'overwrite_remote_local_full'`、`'cancel'`）。
/// 选择通过 appEvent 的 `selectSyncMode` 事件回传。弹窗未选择就关闭、或被 [removeSyncModeEvent] 取消时，
/// future 以 `Exception('cancel')` 结束。同一时间只保留一个等待：再次调用会先取消上一个。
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

/// 取消正在等待的模式选择（future 以 cancel 异常结束）并关闭弹窗；没有等待时什么也不做。
void removeSyncModeEvent() {
  if (_removeEvent == null) return;
  _removeEvent!();
  _removeEvent = null;
  _closeSyncModeModal();
}
