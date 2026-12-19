import '../../utils/native_modules/background_timer.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import 'dart:async';
import 'dart:math';

import '../../config/global_data.dart';
import '../../utils/legacy_string.dart' show legacyString, legacyJsonEqual;
import '../../utils/legacy_undefined.dart';
import '../../utils/legacy_object_property.dart' show legacyStrictEqual;
import '../../store/player/state.dart';
import '../../store/setting/state.dart';
import '../../event/app_event.dart';
import '../../utils/music_sdk/index.dart' show sourceMediaHeaders;
import 'track_player.dart';

final List<Track> _list = [];

const _defaultUserAgent =
    'Mozilla/5.0 (Linux; Android 10; Pixel 3) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/79.0.3945.79 Mobile Safari/537.36';
final _httpRxp = RegExp(r'^(https?://.+|/.+)');
final _random = Random();

class PlayListState {
  bool isPlaying = false;
  double prevDuration = -1;
}

final state = PlayListState();

Map<String, dynamic> _formatMusicInfo(Map<String, dynamic> musicInfo) {
  final info = musicInfo.containsKey('progress')
      ? legacyProperty(legacyProperty(musicInfo, 'metadata'), 'musicInfo')
      : musicInfo;
  final meta = legacyProperty(info, 'meta');
  return {
    'id': legacyProperty(musicInfo, 'id'),
    'pic': legacyProperty(meta, 'picUrl'),
    'name': legacyProperty(info, 'name'),
    'singer': legacyProperty(info, 'singer'),
    'album': legacyProperty(meta, 'albumName'),
    'source': legacyProperty(info, 'source'),
  };
}

dynamic _getCurrentFullLyric(dynamic targetId) {
  final lyric = legacyProperty(playerState.musicInfo, 'lrc');
  return legacyTruthy(settingState.setting['player.isShowBluetoothFullLyric']) &&
      legacyTruthy(targetId) &&
      legacyJsonEqual(legacyProperty(playerState.musicInfo, 'id'), targetId) &&
      legacyTruthy(lyric) ? lyric : legacyUndefined;
}

List<Track> _buildTracks(Map<String, dynamic> musicInfo, [dynamic url, dynamic duration = legacyUndefined]) {
  final mInfo = _formatMusicInfo(musicInfo);
  final track = <Track>[];
  final album = legacyTruthy(mInfo['album']) ? mInfo['album'] : legacyUndefined;
  final pic = mInfo['pic'];
  final artwork = legacyTruthy(settingState.setting['player.isShowNotificationImage']) &&
      legacyTruthy(pic) && _httpRxp.hasMatch(legacyString(pic)) ? pic : legacyUndefined;
  final lyric = _getCurrentFullLyric(mInfo['id']);
  final name = legacyTruthy(mInfo['name']) ? mInfo['name'] : 'Unknow';
  final singer = legacyTruthy(mInfo['singer']) ? mInfo['singer'] : 'Unknow';
  final id = legacyString(mInfo['id']);
  if (legacyTruthy(url)) {
    track.add(legacySongObject({
      'id': '${id}__//${_random.nextDouble()}__//${legacyString(url)}',
      'url': url,
      'title': name,
      'artist': singer,
      'album': album,
      'artwork': artwork,
      'userAgent': _defaultUserAgent,
      // 平台要求的额外请求头（哔哩哔哩：Referer）
      if (sourceMediaHeaders(mInfo['source']) case final headers?) 'headers': headers,
      'musicId': mInfo['id'],
      'lyric': lyric,
      'duration': duration,
    }));
  }
  track.add(legacySongObject({
    'id': '${id}__//${_random.nextDouble()}__//default',
    'url': defaultUrl,
    'title': name,
    'artist': singer,
    'album': album,
    'artwork': artwork,
    'musicId': mInfo['id'],
    'lyric': lyric,
    'duration': 0,
  }));
  return track;
}

bool isTempTrack(String trackId) => RegExp(r'//default$').hasMatch(trackId);

Future<String?> getCurrentTrackId() async {
  final idx = await trackPlayer.getCurrentTrack();
  if (idx == null || idx < 0 || idx >= _list.length) return null;
  return _list[idx]['id'] as String?;
}

Future<Track?> getCurrentTrack() async {
  final idx = await trackPlayer.getCurrentTrack();
  if (idx == null || idx < 0 || idx >= _list.length) return null;
  return _list[idx];
}

/// musicInfo: playerState.musicInfo（Muselo.Player.MusicInfo）
Future<void> updateMetaData(Map<String, dynamic> musicInfo, bool isPlay, [bool force = false]) async {
  if (!force && isPlay == state.isPlaying) {
    final duration = await trackPlayer.getDuration();
    if (state.prevDuration != duration) {
      state.prevDuration = duration;
      final trackInfo = await getCurrentTrack();
      if (trackInfo != null) delayUpdateMusicInfo(musicInfo);
    }
  } else {
    final duration = await trackPlayer.getDuration();
    final trackInfo = await getCurrentTrack();
    state.prevDuration = duration;
    if (trackInfo != null) delayUpdateMusicInfo(musicInfo);
  }
}

Future<void> initTrackInfo(Map<String, dynamic> musicInfo, Map<String, dynamic> mInfo) async {
  final tracks = _buildTracks(musicInfo);
  await trackPlayer.add(tracks).then((_) => _list.addAll(tracks));
  final queue = await trackPlayer.getQueue();
  await trackPlayer.skip(queue.indexWhere((t) => t['id'] == tracks[0]['id']));
  delayUpdateMusicInfo(mInfo);
}

Future<void> _handlePlayMusic(Map<String, dynamic> musicInfo, dynamic url, dynamic time) async {
  final tracks = _buildTracks(musicInfo, url);
  final track = tracks[0];
  final currentTrackIndex = await trackPlayer.getCurrentTrack();
  await trackPlayer.add(tracks).then((_) => _list.addAll(tracks));
  final queue = await trackPlayer.getQueue();
  final loaded = await trackPlayer.skip(queue.indexWhere((t) => t['id'] == track['id']));
  playLog('切到新曲 loaded=$loaded current=$currentTrackIndex');

  if (loaded && currentTrackIndex == null) {
    if (!isTempTrack(track['id'] as String)) {
      if (legacyTruthy(time)) await trackPlayer.seekTo(time);
      if (muselo.restorePlayInfo != null) {
        await trackPlayer.pause();
        muselo.restorePlayInfo = null;
      } else {
        await trackPlayer.play();
      }
    }
  } else if (loaded) {
    await trackPlayer.pause();
    if (!isTempTrack(track['id'] as String)) {
      await trackPlayer.seekTo(time);
      await trackPlayer.play();
    }
  }

  if (queue.length > 2) {
    unawaited(trackPlayer.remove(List.generate(queue.length - 2, (i) => i)).then((_) {
      if (_list.length > 2) _list.removeRange(0, _list.length - 2);
    }));
  }
}

Future<void> _playPromise = Future.value();
double _actionId = _random.nextDouble();

/// 换曲操作卡住（播放器打开文件一直不返回）时，不能让后续所有换曲都排在它后面永远不执行：
/// 超过时限就放行队列并按播放出错处理（刷新链接重试，仍失败则切下一首），而不是一直停在「歌曲链接获取中」。
/// 引擎打开文件自身有 20 秒超时，这里的时限只兜底。
const _playActionLimit = Duration(seconds: 60);

void playMusic(Map<String, dynamic> musicInfo, dynamic url, dynamic time) {
  final id = _actionId = _random.nextDouble();
  _playPromise.whenComplete(() {
    if (id != _actionId) return;
    var timedOut = false;
    final action = _handlePlayMusic(musicInfo, url, time).catchError((Object e) {
      // ignore: avoid_print
      print('playMusic error: $e');
      playLog('换曲出错 $e');
    });
    _playPromise = backgroundDeadline<void>(action, _playActionLimit, onTimeout: () {
      timedOut = true;
    }).whenComplete(() {
      if (id != _actionId) return;
      if (timedOut) {
        playLog('换曲超过 ${_playActionLimit.inSeconds} 秒未完成');
        appEvent.playerError();
        return;
      }
      _watchStart(id);
    });
  });
}

/// 换曲完成后播放器仍可能一直停在加载（状态事件在取链期间被忽略，原有的加载超时也就不会启动）。
/// 一段时间后仍应播放却没进入播放/暂停，按播放出错处理。
void _watchStart(double id) {
  backgroundTimeout(const Duration(seconds: 20), () async {
    if (id != _actionId || !playerState.isPlay || muselo.isPlayedStop) return;
    final state = await trackPlayer.getState();
    if (id != _actionId) return;
    if (state == TPState.playing || state == TPState.paused) return;
    if (state == TPState.ready) {
      // 已就绪却没在播放：play 被跳过（例如音频会话没能激活），再请求一次播放。
      playLog('换曲 20 秒后已就绪但未播放，重新请求播放');
      await trackPlayer.play();
      return;
    }
    playLog('换曲 20 秒后仍未开始播放 state=${state.name}');
    appEvent.playerError();
  });
}

dynamic _prevArtwork = legacyUndefined;
Future<void> _updateMetaInfo(Map<String, dynamic> mInfo) async {
  final isShowNotificationImage = legacyTruthy(settingState.setting['player.isShowNotificationImage']);
  state.isPlaying = await trackPlayer.getState() == TPState.playing;
  final pic = legacyProperty(mInfo, 'pic');
  final artwork = isShowNotificationImage ? (legacyNullish(pic) ? _prevArtwork : pic) : legacyUndefined;
  if (legacyTruthy(pic)) _prevArtwork = pic;
  final name = legacyProperty(mInfo, 'name');
  final singer = legacyProperty(mInfo, 'singer');
  final lastLyric = playerState.lastLyric;
  final dynamic title = legacyNullish(lastLyric) ? (legacyNullish(name) ? 'Unknow' : name) : lastLyric;
  final dynamic artist = legacyNullish(lastLyric)
      ? (legacyNullish(singer) ? 'Unknow' : singer)
      : '${legacyString(name)}${legacyTruthy(singer) ? ' - ${legacyString(singer)}' : ''}';
  final album = legacyProperty(mInfo, 'album');
  await trackPlayer.updateNowPlayingMetadata(legacySongObject({
    'title': title,
    'artist': artist,
    'album': legacyNullish(album) ? legacyUndefined : album,
    'artwork': artwork,
    'duration': legacyTruthy(state.prevDuration) ? state.prevDuration : 0,
    'lyric': _getCurrentFullLyric(legacyProperty(mInfo, 'id')),
  }), state.isPlaying);
}

/// 解决快速切歌导致的通知栏歌曲信息与当前播放歌曲对不上的问题
class _DebounceUpdateMetaInfoTools {
  Future<void> updateMetaPromise = Future.value();
  Map<String, dynamic>? musicInfo;

  void Function(Map<String, dynamic>) debounce(Future<void> Function(Map<String, dynamic>) fn) {
    var isDelayRun = false;
    Timer? timer;
    Map<String, dynamic>? musicInfo0;
    return (musicInfo) {
      timer?.cancel();
      timer = null;
      if (isDelayRun) {
        musicInfo0 = musicInfo;
        timer = backgroundTimeout(const Duration(milliseconds: 500), () {
          timer = null;
          final m = musicInfo0;
          musicInfo0 = null;
          if (m == null) return;
          fn(m);
        });
      } else {
        isDelayRun = true;
        fn(musicInfo);
        backgroundTimeout(const Duration(milliseconds: 500), () => isDelayRun = false);
      }
    };
  }

  void Function(Map<String, dynamic>) init() {
    return debounce((musicInfo) async {
      this.musicInfo = musicInfo;
      await updateMetaPromise;
      if (this.musicInfo != null && legacyStrictEqual(legacyProperty(this.musicInfo, 'id'), legacyProperty(musicInfo, 'id'))) {
        updateMetaPromise = _updateMetaInfo(musicInfo).catchError((_) {});
      }
    });
  }
}

final void Function(Map<String, dynamic> musicInfo) delayUpdateMusicInfo = _DebounceUpdateMetaInfoTools().init();
