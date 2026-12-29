/// 同步连接状态：是否已连接及提示信息。
class SyncStatus {
  bool status;
  String? message;
  SyncStatus({this.status = false, this.message = ''});
  SyncStatus copy() => SyncStatus(status: status, message: message);
  @override
  String toString() => 'SyncStatus(status: $status, message: $message)';
}

/// 同步模块的全局状态。
class SyncState {
  final SyncStatus status = SyncStatus();
  dynamic serverName = '';

  /// 同步类型：'list' 或 'dislike'。
  String type = 'list';
  String syncModeComponentId = '';
}

final state = SyncState();
final syncState = state;
