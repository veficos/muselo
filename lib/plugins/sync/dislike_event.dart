// ignore_for_file: non_constant_identifier_names
import 'dart:async';

import '../../event/dislike_event.dart';
import '../../models/types.dart';
import '../../store/dislike_list/state.dart';

/// 把一条本地变更 `{action, data?}` 发给同步服务。
typedef SendDislikeAction = FutureOr<void> Function(Map<String, dynamic> action);

/// 本地「不喜欢」规则文本。
Future<String> getLocalDislikeData() async {
  return state.dislikeInfo.rules;
}

/// 用服务端数据覆盖本地规则（标记为远程来源，不会再被推回服务端）。
Future<void> setLocalDislikeData(String listData) async {
  await dislikeEvent.dislike_data_overwrite(listData, true);
}

/// 监听本地「不喜欢」变更并转发；来自远程的变更（isRemote）不转发，避免回环。返回取消监听的函数。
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

/// 把服务端推来的变更应用到本地；未知 action 抛出异常。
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
