import '../../config/legacy_values.dart';
import '../../store/player/action.dart' as player_actions;
import '../../store/player/state.dart';
import 'player.dart';

/// 添加歌曲到稍后播放列表  list: [{listId, musicInfo, isTop?}]
void addTempPlayList(List<Map<String, dynamic>> list) {
  player_actions.addTempPlayList(list);
  if (!legacyTruthy(playerState.playMusicInfo['musicInfo'])) playNext();
}

/// 从稍后播放列表移除歌曲
void removeTempPlayList(int index) => player_actions.removeTempPlayList(index);

/// 清空稍后播放列表
void clearTempPlayeList() => player_actions.clearTempPlayeList();
