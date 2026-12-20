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

  /// 音频源、平台源每个脚本的初始化状态（这两类源同时运行全部脚本）：种类 → 脚本 id → 状态。
  final Map<String, Map<String, UserApiStatus>> scriptStatuses = {'audio': {}, 'platform': {}};

  /// 音乐源的状态；[kind] 为 `audio` / `platform` 时取该类脚本 [id] 的状态。
  UserApiStatus statusOf(String kind, [String? id]) => kind == 'music'
      ? status
      : ((scriptStatuses[kind] ??= {})[id ?? ''] ??= UserApiStatus(status: false, message: 'initing'));
}

/// [kind] 对应的状态变化事件名。
String userApiStatusEventName(String kind) => kind == 'music' ? 'status_changed' : '${kind}_status_changed';

final state = UserApiState();
