import '../../config/constant.dart';
import '../../event/app_event.dart';
import '../../models/types.dart';
import '../../store/player/action.dart' as player_actions;
import '../../store/player/state.dart';
import '../../utils/list_manage.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../utils/legacy_undefined.dart';
import '../../utils/legacy_array_property.dart';
import 'progress.dart';

/// 合并更新播放器显示用的歌曲信息（歌名、封面、歌词等）。
void setMusicInfo(Map<String, dynamic> musicInfo) =>
    player_actions.setMusicInfo(musicInfo);

/// 记录加载失败的封面地址，之后不再尝试显示它。
void setLoadErrorPicUrl(String url) => player_actions.setLoadErrorPicUrl(url);

/// 记录最近一行歌词（不传表示清除）。
void setLastLyric([dynamic lrc = legacyUndefined]) => player_actions.setLastLyric(lrc);

/// 设置正在播放的列表 id。
void setPlayListId(dynamic listId) => player_actions.setPlayListId(listId);

/// 播放位置：[playIndex] 是歌曲在播放项所属列表中的下标；[playerPlayIndex] 是播放器在当前播放列表中的位置，
/// 用于计算上一首/下一首。找不到时为 -1。
typedef PlayIndexInfo = ({int playIndex, int playerPlayIndex});

/// 按当前播放项重新计算播放位置并写入 store（列表内容变化后调用）。
PlayIndexInfo updatePlayIndex() {
  final indexInfo = getPlayIndex(
    legacyProperty(playerState.playMusicInfo, 'listId'),
    legacyProperty(playerState.playMusicInfo, 'musicInfo'),
    legacyProperty(playerState.playMusicInfo, 'isTempPlay'),
  );
  player_actions.updatePlayIndex(
    indexInfo.playIndex,
    indexInfo.playerPlayIndex,
  );
  return indexInfo;
}

/// 计算播放位置。
///
/// 非临时播放时 playerPlayIndex 跟随歌曲位置；歌曲已不在列表中时退回前一个位置（越过开头则回到末尾），
/// 这样「下一首」仍能接着原来的位置播放。
PlayIndexInfo getPlayIndex(
  dynamic listId,
  dynamic musicInfo,
  dynamic isTempPlay,
) {
  final playInfo = playerState.playInfo;
  final playerList = getListMusicSync(legacyProperty(playInfo, 'playerListId'));

  var playIndex = -1;
  var playerPlayIndex = -1;
  if (playerList.isNotEmpty) {
    final i = playInfo['playerPlayIndex'] as int;
    playerPlayIndex = i < playerList.length - 1 ? i : playerList.length - 1;
  }

  final list = getListMusicSync(listId);
  if (list.isNotEmpty && legacyTruthy(musicInfo)) {
    final currentId = legacyProperty(musicInfo, 'id');
    playIndex = list.indexWhere(
      (m) => legacyJsonEqual(legacyProperty(m, 'id'), currentId),
    );
    if (!legacyTruthy(isTempPlay)) {
      if (playIndex < 0) {
        playerPlayIndex = playerPlayIndex < 1
            ? (list.length - 1)
            : (playerPlayIndex - 1);
      } else {
        playerPlayIndex = playIndex;
      }
    }
  }
  return (playIndex: playIndex, playerPlayIndex: playerPlayIndex);
}

/// 清空播放器显示用的歌曲信息。
void resetPlayerMusicInfo() {
  setMusicInfo({
    'id': null,
    'pic': null,
    'lrc': null,
    'tlrc': null,
    'rlrc': null,
    'muselolrc': null,
    'rawlrc': null,
    'name': '',
    'singer': '',
    'album': '',
  });
}

/// 用歌曲（或下载列表项）的基本信息更新播放器显示，歌词先清空等待重新加载。
void _setPlayerMusicInfo(dynamic musicInfo) {
  if (!legacyTruthy(musicInfo)) {
    resetPlayerMusicInfo();
    return;
  }
  if (musicInfo is! Map && musicInfo is! List && musicInfo is! LegacyArrayBuiltin) {
    throw ArgumentError('Right operand of in is not an object');
  }
  final isDownload = musicInfo is Map && musicInfo.containsKey('progress');
  final m = isDownload
      ? legacyProperty(legacyProperty(musicInfo, 'metadata'), 'musicInfo')
      : musicInfo;
  final meta = legacyProperty(m, 'meta');
  setMusicInfo({
    'id': legacyProperty(musicInfo, 'id'),
    'pic': legacyProperty(meta, 'picUrl'),
    'name': legacyProperty(m, 'name'),
    'singer': legacyProperty(m, 'singer'),
    'album': legacyNullish(legacyProperty(meta, 'albumName')) ? '' : legacyProperty(meta, 'albumName'),
    'lrc': null, 'tlrc': null, 'rlrc': null, 'muselolrc': null, 'rawlrc': null,
  });
}

/// 设置当前播放项：更新 store、重置进度并计算播放位置；[musicInfo] 为空表示清空播放项。
///
/// 设置了歌曲时发出 musicToggled 事件。
void setPlayMusicInfo(
  dynamic listId,
  dynamic musicInfo, [
  dynamic isTempPlay = false,
]) {
  if (isTempPlay is LegacyUndefined) isTempPlay = false;
  player_actions.setPlayMusicInfo(listId, musicInfo, isTempPlay);
  _setPlayerMusicInfo(musicInfo);

  setProgress(0, 0);

  if (legacyNullish(musicInfo)) {
    player_actions.updatePlayIndex(-1, -1);
    setPlayListId(null);
  } else {
    final info = getPlayIndex(listId, musicInfo, isTempPlay);
    player_actions.updatePlayIndex(info.playIndex, info.playerPlayIndex);
    appEvent.musicToggled();
  }
}

/// 取列表歌曲用于切歌；下载列表不参与（返回空列表）。
List<MusicInfo> getList(dynamic listId) {
  return legacyJsonEqual(listId, ListIds.download) ? [] : getListMusicSync(listId);
}
