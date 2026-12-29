import '../../config/legacy_values.dart';
import '../../store/player/action.dart' as player_actions;
import '../../store/player/state.dart';
import 'player.dart';

/// 把歌曲加入「稍后播放」队列；[list] 每项为 `{listId, musicInfo, isTop?}`，isTop 为 true 时插到队首。
///
/// 当前没有播放项时立即开始播放队列。
void addTempPlayList(List<Map<String, dynamic>> list) {
  player_actions.addTempPlayList(list);
  if (!legacyTruthy(playerState.playMusicInfo['musicInfo'])) playNext();
}

/// 从稍后播放队列移除第 [index] 项。
void removeTempPlayList(int index) => player_actions.removeTempPlayList(index);

/// 把稍后播放的第 [from] 项移到第 [to] 位。
void moveTempPlayList(int from, int to) => player_actions.moveTempPlayList(from, to);

/// 清空稍后播放队列。
void clearTempPlayeList() => player_actions.clearTempPlayeList();
