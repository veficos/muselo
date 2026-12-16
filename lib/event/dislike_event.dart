// ignore_for_file: non_constant_identifier_names
import '../core/dislike_list.dart' as core_dislike;
import '../models/types.dart';
import '../utils/data.dart' as data;
import '../utils/dislike_manage.dart' as dm;
import 'event.dart';

Future<void> _updateList(dm.DislikeInfo dislikeInfo) async {
  await data.saveDislikeListRules(dislikeInfo.rules);
  core_dislike.setDislikeInfo(dislikeInfo);
}

class DislikeEvent extends Event {
  void dislike_changed() {
    emit('dislike_changed');
  }

  /// 覆盖整个列表数据
  Future<void> dislike_data_overwrite(String dislikeData, [bool isRemote = false]) async {
    final dislikeInfo = await dm.overwirteDislikeInfo(dislikeData);
    await _updateList(dislikeInfo);
    emit('dislike_data_overwrite', [dislikeData, isRemote]);
    dislike_changed();
  }

  /// 批量添加不喜欢的歌曲  musicInfo: [{name, singer}]
  Future<void> dislike_music_add(List<Map<String, dynamic>> musicInfo, [bool isRemote = false]) async {
    musicInfo = asMapList(musicInfo);
    final dislikeInfo = await dm.addDislikeInfo(musicInfo);
    await _updateList(dislikeInfo);
    emit('dislike_music_add', [musicInfo, isRemote]);
    dislike_changed();
  }

  /// 清空列表
  Future<void> dislike_music_clear([bool isRemote = false]) async {
    final dislikeInfo = await dm.clearDislikeInfo();
    await _updateList(dislikeInfo);
    emit('dislike_music_clear', [isRemote]);
    dislike_changed();
  }
}

DislikeEvent createDislikeEventHub() => DislikeEvent();

final dislikeEvent = createDislikeEventHub();
