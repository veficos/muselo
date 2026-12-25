import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/types.dart';
import '../../utils/legacy_undefined.dart';

/// 播放器的内存状态（单例 [playerState]，别名 state）；通过 action.dart 中的函数修改以便广播事件。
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
  /// 当前歌曲用于展示的信息（封面、各类歌词、名称等），与列表中的原始歌曲信息分开保存。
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

  /// playMusicInfo 中的歌曲信息。
  Map<String, dynamic>? get playMusicInfoMusicInfo => playMusicInfo['musicInfo'] as Map<String, dynamic>?;
  dynamic get playMusicInfoListId => legacyProperty(playMusicInfo, 'listId');
  dynamic get playerListId => legacyProperty(playInfo, 'playerListId');
  int get playIndex => playInfo['playIndex'] as int;
  int get playerPlayIndex => playInfo['playerPlayIndex'] as int;
  dynamic get nowPlayTime => legacyProperty(progress, 'nowPlayTime');
  dynamic get maxPlayTime => legacyProperty(progress, 'maxPlayTime');
}

final playerState = PlayerState();

/// 当前歌曲是否取不到歌词（获取失败，或取到但内容为空）。歌词页据此在中央显示「此歌没有歌词」。
/// 不能用 statusText 判断，因为它会被播放、加载等状态文字覆盖。换歌开始获取歌词时复位为 false。
final ValueNotifier<bool> lyricUnavailable = ValueNotifier(false);
final state = playerState;

/// 是否为下载列表条目（带 progress 字段）。
bool isDownloadMusicInfo(Map<String, dynamic>? m) => m != null && m.containsKey('progress');

/// 取出真正的歌曲信息：下载列表条目返回其 metadata.musicInfo，其他直接返回自身。
MusicInfo toMusicInfo(Map<String, dynamic> m) => isDownloadMusicInfo(m) ? asMap(asMap(m['metadata'])['musicInfo']) : m;
