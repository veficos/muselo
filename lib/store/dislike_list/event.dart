// ignore_for_file: non_constant_identifier_names
import '../../event/event.dart';

/// 「不喜欢」列表的事件总线；事件名沿用 snake_case（因此上面关闭了命名 lint）。
class DislikeListStoreEvent extends Event {
  void dislike_changed() {
    emit('dislike_changed');
  }
}

final event = DislikeListStoreEvent();
