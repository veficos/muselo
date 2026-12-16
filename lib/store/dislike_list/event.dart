// ignore_for_file: non_constant_identifier_names
import '../../event/event.dart';

class DislikeListStoreEvent extends Event {
  void dislike_changed() {
    emit('dislike_changed');
  }
}

final event = DislikeListStoreEvent();
