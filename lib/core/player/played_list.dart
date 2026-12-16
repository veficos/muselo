import '../../store/player/action.dart' as player_actions;

/// 将歌曲添加到已播放列表  playMusicInfo: {musicInfo, listId, isTempPlay}
void addPlayedList(Map<String, dynamic> playMusicInfo) => player_actions.addPlayedList(playMusicInfo);

/// 将歌曲从已播放列表移除
void removePlayedList(int index) => player_actions.removePlayedList(index);

/// 清空已播放列表
void clearPlayedList() => player_actions.clearPlayedList();
