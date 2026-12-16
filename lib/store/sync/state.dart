/// Muselo.Sync.Status
class SyncStatus {
  bool status;
  String? message;
  SyncStatus({this.status = false, this.message = ''});
  SyncStatus copy() => SyncStatus(status: status, message: message);
  @override
  String toString() => 'SyncStatus(status: $status, message: $message)';
}

class SyncState {
  final SyncStatus status = SyncStatus();
  dynamic serverName = '';

  /// keyof Muselo.Sync.ModeTypes: 'list' | 'dislike'
  String type = 'list';
  String syncModeComponentId = '';
}

final state = SyncState();
final syncState = state;
