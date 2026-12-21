import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/types.dart';
import '../../utils/legacy_undefined.dart';

class PlayerState {
  Map<String, dynamic> playInfo = {
    'playIndex': -1,
    'playerListId': null,
    'playerPlayIndex': -1,
  };
  Map<String, dynamic> playMusicInfo = {
    'listId': null,
    'musicInfo': null,
    'isTempPlay': false,
  };
  Map<String, dynamic> musicInfo = {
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
  };

  bool isPlay = false;
  String statusText = '';
  String loadErrorPicUrl = '';

  List<Map<String, dynamic>> playedList = [];
  List<Map<String, dynamic>> tempPlayList = [];

  Map<String, dynamic> progress = {
    'nowPlayTime': 0.0,
    'maxPlayTime': 0.0,
    'progress': 0.0,
    'nowPlayTimeStr': '00:00',
    'maxPlayTimeStr': '00:00',
  };

  dynamic lastLyric = legacyUndefined;

  /// playMusicInfo.musicInfo
  Map<String, dynamic>? get playMusicInfoMusicInfo => playMusicInfo['musicInfo'] as Map<String, dynamic>?;
  dynamic get playMusicInfoListId => legacyProperty(playMusicInfo, 'listId');
  dynamic get playerListId => legacyProperty(playInfo, 'playerListId');
  int get playIndex => playInfo['playIndex'] as int;
  int get playerPlayIndex => playInfo['playerPlayIndex'] as int;
  dynamic get nowPlayTime => legacyProperty(progress, 'nowPlayTime');
  dynamic get maxPlayTime => legacyProperty(progress, 'maxPlayTime');
}

final playerState = PlayerState();

/// 当前歌曲取不到歌词（获取失败，或取到了但没有内容）。歌词页据此在中间显示「此歌没有歌词」；
/// 不用 statusText 判断，因为它会被播放、加载等状态文字覆盖。换歌开始取歌词时复位。
final ValueNotifier<bool> lyricUnavailable = ValueNotifier(false);
final state = playerState;

/// 'progress' in musicInfo
bool isDownloadMusicInfo(Map<String, dynamic>? m) => m != null && m.containsKey('progress');

/// 对 Muselo.Download.ListItem 取 metadata.musicInfo，否则返回自身
MusicInfo toMusicInfo(Map<String, dynamic> m) => isDownloadMusicInfo(m) ? asMap(asMap(m['metadata'])['musicInfo']) : m;
