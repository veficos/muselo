import '../../store/player/action.dart' as player_actions;

/// 把歌曲加入已播放列表；[playMusicInfo] 为 `{musicInfo, listId, isTempPlay}`。
void addPlayedList(Map<String, dynamic> playMusicInfo) => player_actions.addPlayedList(playMusicInfo);

/// 从已播放列表移除第 [index] 项。
void removePlayedList(int index) => player_actions.removePlayedList(index);

/// 清空已播放列表。
void clearPlayedList() => player_actions.clearPlayedList();
