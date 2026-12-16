// ignore_for_file: non_constant_identifier_names
import 'dart:async';

import '../../event/dislike_event.dart';
import '../../models/types.dart';
import '../../store/dislike_list/state.dart';

typedef SendDislikeAction = FutureOr<void> Function(Map<String, dynamic> action);

Future<String> getLocalDislikeData() async {
  return state.dislikeInfo.rules;
}

Future<void> setLocalDislikeData(String listData) async {
  await dislikeEvent.dislike_data_overwrite(listData, true);
}

void Function() registerDislikeActionEvent(SendDislikeAction sendDislikeAction) {
  Future<void> dislike_music_add(List<Map<String, dynamic>> listData, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendDislikeAction({'action': 'dislike_music_add', 'data': listData});
  }

  Future<void> dislike_data_overwrite(String listInfos, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendDislikeAction({'action': 'dislike_data_overwrite', 'data': listInfos});
  }

  Future<void> dislike_music_clear([bool isRemote = false]) async {
    if (isRemote) return;
    await sendDislikeAction({'action': 'dislike_music_clear'});
  }

  dislikeEvent.on('dislike_music_add', dislike_music_add);
  dislikeEvent.on('dislike_data_overwrite', dislike_data_overwrite);
  dislikeEvent.on('dislike_music_clear', dislike_music_clear);
  return () {
    dislikeEvent.off('dislike_music_add', dislike_music_add);
    dislikeEvent.off('dislike_data_overwrite', dislike_data_overwrite);
    dislikeEvent.off('dislike_music_clear', dislike_music_clear);
  };
}

Future<void> handleRemoteDislikeAction(Map<String, dynamic> event) async {
  switch (event['action']) {
    case 'dislike_music_add':
      await dislikeEvent.dislike_music_add(asMapList(event['data']), true);
      break;
    case 'dislike_data_overwrite':
      await dislikeEvent.dislike_data_overwrite((event['data'] ?? '').toString(), true);
      break;
    case 'dislike_music_clear':
      await dislikeEvent.dislike_music_clear(true);
      break;
    default:
      throw Exception('unknown dislike sync action');
  }
}
