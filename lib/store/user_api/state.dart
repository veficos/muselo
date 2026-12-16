class UserApiStatus {
  dynamic status;
  dynamic message;
  UserApiStatus({this.status = false, this.message});
  UserApiStatus copy() => UserApiStatus(status: status, message: message);
}

class UserApiState {
  /// Muselo.UserApi.UserApiInfo[]
  List<Map<String, dynamic>> list = [];
  final UserApiStatus status = UserApiStatus(status: false, message: 'initing');
}

final state = UserApiState();
