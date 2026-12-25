/// 一个源脚本的初始化状态。
class UserApiStatus {
  dynamic status;
  dynamic message;
  UserApiStatus({this.status = false, this.message});
  UserApiStatus copy() => UserApiStatus(status: status, message: message);
}

/// 自定义源模块的全局状态。
class UserApiState {
  /// 已安装的自定义源信息列表。
  List<Map<String, dynamic>> list = [];
  /// 音乐源脚本的初始化状态。
  final UserApiStatus status = UserApiStatus(status: false, message: 'initing');

  /// 音频源、平台源各脚本的初始化状态（这两类源会同时运行全部脚本，所以按脚本区分）：种类 → 脚本 id → 状态。
  final Map<String, Map<String, UserApiStatus>> scriptStatuses = {'audio': {}, 'platform': {}};

  /// [kind] 为 'music' 时返回音乐源状态，否则返回该类脚本 [id] 的状态（不存在则创建为 initing）。
  UserApiStatus statusOf(String kind, [String? id]) => kind == 'music'
      ? status
      : ((scriptStatuses[kind] ??= {})[id ?? ''] ??= UserApiStatus(status: false, message: 'initing'));
}

/// [kind] 对应的状态变化事件名。
String userApiStatusEventName(String kind) => kind == 'music' ? 'status_changed' : '${kind}_status_changed';

final state = UserApiState();
