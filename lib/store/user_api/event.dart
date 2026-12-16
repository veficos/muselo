// ignore_for_file: non_constant_identifier_names
import '../../event/event.dart';
import 'state.dart';

class UserApiEvent extends Event {
  void status_changed(UserApiStatus status) => emit('status_changed', [status]);

  void list_changed(List<Map<String, dynamic>> list) => emit('list_changed', [list]);
}

final event = UserApiEvent();
