import '../../event/state_event.dart';
import '../../utils/common.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/legacy_array.dart';
import '../../utils/legacy_string.dart' show legacyJsonEqual, legacyJsonNumber;
import '../../utils/legacy_undefined.dart';
import 'state.dart';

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

void updatePlayIndex(int playIndex, int playerPlayIndex) {
  state.playInfo['playIndex'] = playIndex;
  state.playInfo['playerPlayIndex'] = playerPlayIndex;
  stateEvent.playInfoChanged({...state.playInfo});
}

void setPlayListId(dynamic playerListId) {
  state.playInfo['playerListId'] = playerListId;
  stateEvent.playInfoChanged({...state.playInfo});
}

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

/// 仅更新 [musicInfo] 中出现的 key（值为 LegacyUndefined 的跳过，值可为 null），随后广播 playerMusicInfoChanged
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

/// list: Muselo.Player.TempPlayListItem[] = [{listId, musicInfo, isTop?}]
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

void clearTempPlayeList() {
  state.tempPlayList = [];
  stateEvent.playTempPlayListChanged(_listEventValue(state.tempPlayList));
}

void setLoadErrorPicUrl(String url) {
  state.loadErrorPicUrl = url;
}

void setLastLyric([dynamic lrc = legacyUndefined]) {
  state.lastLyric = lrc;
}
