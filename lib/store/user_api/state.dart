class UserApiStatus {
  dynamic status;
  dynamic message;
  UserApiStatus({this.status = false, this.message});
  UserApiStatus copy() => UserApiStatus(status: status, message: message);
}

class UserApiState {
  /// Muselo.UserApi.UserApiInfo[]
  List<Map<String, dynamic>> list = [];
  /// 音乐源脚本的初始化状态。
  final UserApiStatus status = UserApiStatus(status: false, message: 'initing');

  /// 每个音频源脚本的初始化状态（音频源同时运行全部脚本）：脚本 id → 状态。
  final Map<String, UserApiStatus> audioStatuses = {};

  /// 音乐源的状态；[kind] 为 `audio` 时取音频源脚本 [id] 的状态。
  UserApiStatus statusOf(String kind, [String? id]) =>
      kind == 'audio' ? (audioStatuses[id ?? ''] ??= UserApiStatus(status: false, message: 'initing')) : status;
}

/// [kind] 对应的状态变化事件名。
String userApiStatusEventName(String kind) => kind == 'audio' ? 'audio_status_changed' : 'status_changed';

final state = UserApiState();
