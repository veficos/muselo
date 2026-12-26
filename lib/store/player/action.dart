import '../../event/state_event.dart';
import '../../utils/common.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/legacy_array.dart';
import '../../utils/legacy_string.dart' show legacyJsonEqual, legacyJsonNumber;
import '../../utils/legacy_undefined.dart';
import 'state.dart';

// 修改播放器状态的入口：每个函数更新 state 后通过 stateEvent 广播对应事件（多数广播副本，避免监听方修改原对象）。

/// [setMusicInfo] 允许更新的字段。
const _musicInfoKeys = [
  'id',
  'pic',
  'lrc',
  'tlrc',
  'rlrc',
  'muselolrc',
  'rawlrc',
  'name',
  'singer',
  'album',
];

/// 更新当前歌曲在所属列表中的序号与在播放器队列中的序号。
void updatePlayIndex(int playIndex, int playerPlayIndex) {
  state.playInfo['playIndex'] = playIndex;
  state.playInfo['playerPlayIndex'] = playerPlayIndex;
  stateEvent.playInfoChanged({...state.playInfo});
}

/// 设置播放器当前播放的列表 id。
void setPlayListId(dynamic playerListId) {
  state.playInfo['playerListId'] = playerListId;
  stateEvent.playInfoChanged({...state.playInfo});
}

/// 设置正在播放的条目：所属列表、歌曲信息，以及是否来自「稍后播放」（[isTempPlay]，undefined 视为 false）。
void setPlayMusicInfo(
  dynamic listId,
  dynamic musicInfo, [
  dynamic isTempPlay = false,
]) {
  if (isTempPlay is LegacyUndefined) isTempPlay = false;
  state.playMusicInfo = {
    'listId': listId,
    'musicInfo': musicInfo,
    'isTempPlay': isTempPlay,
  };
  stateEvent.playMusicInfoChanged(state.playMusicInfo);
}

/// 合并更新当前歌曲的展示信息：只更新 [musicInfo] 中出现的 [_musicInfoKeys]，
/// 值为 LegacyUndefined 的跳过（null 会被写入），随后广播 playerMusicInfoChanged。
void setMusicInfo(Map<String, dynamic> musicInfo) {
  for (final key in _musicInfoKeys) {
    if (musicInfo.containsKey(key) && musicInfo[key] is! LegacyUndefined) {
      state.musicInfo[key] = musicInfo[key];
    }
  }
  stateEvent.playerMusicInfoChanged({...state.musicInfo});
}

void setIsPlay(bool isPlay) {
  state.isPlay = isPlay;
  stateEvent.playStateChanged(isPlay);
}

void setStatusText(String statusText) {
  state.statusText = statusText;
  stateEvent.playStateTextChanged(statusText);
}

/// 更新当前播放时间（秒）及其文字、进度比例。
void setNowPlayTime(dynamic time) {
  final p = state.progress;
  p['nowPlayTime'] = time;
  p['nowPlayTimeStr'] = formatPlayTime2(time);
  final max = legacyProperty(p, 'maxPlayTime');
  p['progress'] = legacyTruthy(max)
      ? legacyJsonNumber(time) / legacyJsonNumber(max)
      : 0.0;
  stateEvent.playProgressChanged({...p});
}

/// 更新总时长（秒）及其文字、进度比例。
void setMaxplayTime(dynamic time) {
  final p = state.progress;
  p['maxPlayTime'] = time;
  p['maxPlayTimeStr'] = formatPlayTime2(time);
  p['progress'] = legacyTruthy(time)
      ? legacyJsonNumber(legacyProperty(p, 'nowPlayTime')) /
            legacyJsonNumber(time)
      : 0.0;
  stateEvent.playProgressChanged({...p});
}

/// 同时更新当前播放时间与总时长（秒）。
void setProgress(dynamic currentTime, dynamic totalTime) {
  final p = state.progress;
  p['nowPlayTime'] = currentTime;
  p['nowPlayTimeStr'] = formatPlayTime2(currentTime);
  p['maxPlayTime'] = totalTime;
  p['maxPlayTimeStr'] = formatPlayTime2(totalTime);
  p['progress'] = legacyTruthy(totalTime)
      ? legacyJsonNumber(legacyProperty(p, 'nowPlayTime')) /
            legacyJsonNumber(currentTime)
      : 0.0;
  stateEvent.playProgressChanged({...p});
}

/// 记录一首已播放的歌曲（选下一首时用来过滤已播过的歌曲）；已存在相同 id 时忽略。
void addPlayedList(Map<String, dynamic> info) {
  final id = legacyProperty(info['musicInfo'], 'id');
  if (state.playedList.any(
    (m) => legacyJsonEqual(legacyProperty(m['musicInfo'], 'id'), id),
  )) {
    return;
  }
  state.playedList.add(info);
  stateEvent.playPlayedListChanged(_listEventValue(state.playedList));
}

// 列表类事件以「序号字符串 → 元素」的 Map 形式广播，沿用旧事件格式。
Map<String, dynamic> _listEventValue(List<Map<String, dynamic>> list) => {
  for (var i = 0; i < list.length; i++) '$i': list[i],
};

void removePlayedList(dynamic index) {
  legacyRemoveAt(state.playedList, index);
  stateEvent.playPlayedListChanged(_listEventValue(state.playedList));
}

void clearPlayedList() {
  state.playedList = [];
  stateEvent.playPlayedListChanged(_listEventValue(state.playedList));
}

/// 加入「稍后播放」：[list] 的每项为 `{listId, musicInfo, isTop?}`，isTop 为真的插到队首，其余追加到队尾。
void addTempPlayList(List<Map<String, dynamic>> list) {
  final topList = <Map<String, dynamic>>[];
  final bottomList = <Map<String, dynamic>>[];
  for (final item in list) {
    final info = {
      'musicInfo': item['musicInfo'],
      'listId': item['listId'],
      'isTempPlay': true,
    };
    if (legacyTruthy(legacyProperty(item, 'isTop'))) {
      topList.add(info);
    } else {
      bottomList.add(info);
    }
  }
  if (topList.isNotEmpty) arrUnshift(state.tempPlayList, topList);
  if (bottomList.isNotEmpty) arrPush(state.tempPlayList, bottomList);
  stateEvent.playTempPlayListChanged(_listEventValue(state.tempPlayList));
}

void removeTempPlayList(dynamic index) {
  legacyRemoveAt(state.tempPlayList, index);
  stateEvent.playTempPlayListChanged(_listEventValue(state.tempPlayList));
}

/// 把稍后播放的第 [from] 项移到第 [to] 位（下标以移动后的顺序计）。
void moveTempPlayList(int from, int to) {
  final list = state.tempPlayList;
  if (from < 0 || from >= list.length || to < 0 || to >= list.length || from == to) return;
  list.insert(to, list.removeAt(from));
  stateEvent.playTempPlayListChanged(_listEventValue(list));
}

void clearTempPlayeList() {
  state.tempPlayList = [];
  stateEvent.playTempPlayListChanged(_listEventValue(state.tempPlayList));
}

void setLoadErrorPicUrl(String url) {
  state.loadErrorPicUrl = url;
}

/// 记录上一次的歌词；不传参数时置为 undefined。
void setLastLyric([dynamic lrc = legacyUndefined]) {
  state.lastLyric = lrc;
}
