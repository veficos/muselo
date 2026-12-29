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

// 播放队列的组装与通知栏元数据更新。
//
// 每次换曲往播放器队列追加两项：真实曲目和一个 `//default` 结尾的静音占位轨。真实曲目播完后引擎自动前进到占位轨，
// 上层据此判定「播完」并切下一首。队列只保留最后两项，旧项在换曲后异步删除。

/// 与播放器队列同步的本地镜像，用于按下标查曲目 id。
final List<Track> _list = [];

const _defaultUserAgent =
    'Mozilla/5.0 (Linux; Android 10; Pixel 3) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/79.0.3945.79 Mobile Safari/537.36';
final _httpRxp = RegExp(r'^(https?://.+|/.+)');
final _random = Random();

/// 通知栏元数据去重用的状态：上次上报的播放状态与时长。
class PlayListState {
  bool isPlaying = false;
  double prevDuration = -1;
}

final state = PlayListState();

// 下载任务（带 progress）的歌曲信息在 metadata.musicInfo 里，普通歌曲直接取自身。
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

// 仅在开启「蓝牙显示完整歌词」且 targetId 是当前歌曲时返回歌词。
dynamic _getCurrentFullLyric(dynamic targetId) {
  final lyric = legacyProperty(playerState.musicInfo, 'lrc');
  return legacyTruthy(settingState.setting['player.isShowBluetoothFullLyric']) &&
      legacyTruthy(targetId) &&
      legacyJsonEqual(legacyProperty(playerState.musicInfo, 'id'), targetId) &&
      legacyTruthy(lyric) ? lyric : legacyUndefined;
}

/// 播放 [source] 平台的歌曲时 mpv 发出的请求头（User-Agent 加平台要求的额外请求头），预缓冲时照此请求，
/// 拿到的数据与播放时一致。
Map<String, String> mediaRequestHeaders(dynamic source) => {
      'User-Agent': _defaultUserAgent,
      ...?sourceMediaHeaders(source),
    };

// 生成 [真实曲目, 静音占位轨]；url 为空时只有占位轨。id 里拼随机数，保证同一首歌重复加入时也不重复。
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
      // 平台要求的额外请求头（例如哔哩哔哩需要 Referer）。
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

/// 是否为静音占位轨的 id。
bool isTempTrack(String trackId) => RegExp(r'//default$').hasMatch(trackId);

/// 播放器当前曲目的 id；队列为空或下标越界时返回 null。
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

/// 按需刷新通知栏元数据。[musicInfo] 为 playerState.musicInfo。
///
/// 播放状态没变且未 [force] 时，只有时长变化才刷新；刷新经过防抖，见 [delayUpdateMusicInfo]。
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

/// 只装入占位轨并切过去，用于还没有播放链接时先在通知栏展示歌曲信息。
Future<void> initTrackInfo(Map<String, dynamic> musicInfo, Map<String, dynamic> mInfo) async {
  final tracks = _buildTracks(musicInfo);
  await trackPlayer.add(tracks).then((_) => _list.addAll(tracks));
  final queue = await trackPlayer.getQueue();
  await trackPlayer.skip(queue.indexWhere((t) => t['id'] == tracks[0]['id']));
  delayUpdateMusicInfo(mInfo);
}

// 队列原本为空（首次播放）时：恢复播放信息的场景只 seek 不播放，否则 seek 后播放。
// 已有曲目时：先暂停再 seek 到 time 并播放。最后删掉除新加两项外的旧项。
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

// 换曲操作串行执行；_actionId 标识最新一次请求，排队期间被新请求取代的旧请求直接放弃。
Future<void> _playPromise = Future.value();
double _actionId = _random.nextDouble();

/// 单次换曲的兜底时限。
///
/// 播放器打开文件卡住不返回时，不能让后续换曲永远排在它后面：超时后放行队列并按播放出错处理（刷新链接重试，
/// 仍失败则切下一首），避免界面一直停在「歌曲链接获取中」。引擎打开文件本身有 20 秒超时，这里只是兜底。
const _playActionLimit = Duration(seconds: 60);

/// 用 [url] 播放歌曲并跳到 [time] 秒。连续调用时只执行最后一次，前一次完成后才开始。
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

// 换曲完成后播放器仍可能一直停在加载：取链期间的状态事件被忽略，原有的加载超时也不会启动。
// 20 秒后仍应播放却既没在播放也没暂停，就按播放出错处理。
void _watchStart(double id) {
  backgroundTimeout(const Duration(seconds: 20), () async {
    if (id != _actionId || !playerState.isPlay || muselo.isPlayedStop) return;
    final state = await trackPlayer.getState();
    if (id != _actionId) return;
    if (state == TPState.playing || state == TPState.paused) return;
    if (state == TPState.ready) {
      // 已就绪却没在播放，说明 play 被跳过了（例如音频会话没能激活），再请求一次。
      playLog('换曲 20 秒后已就绪但未播放，重新请求播放');
      await trackPlayer.play();
      return;
    }
    playLog('换曲 20 秒后仍未开始播放 state=${state.name}');
    appEvent.playerError();
  });
}

// 新信息没有封面时沿用上一张，避免通知栏封面闪烁。
dynamic _prevArtwork = legacyUndefined;

// 推送通知栏元数据；有当前歌词行时标题显示歌词，艺术家显示「歌名 - 歌手」。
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

// 快速切歌时通知栏信息可能与当前歌曲对不上：更新经 500ms 防抖并串行执行，执行前再核对歌曲 id。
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

/// 防抖后的通知栏元数据更新：首次调用立即执行，500ms 内的后续调用合并为最后一次。
final void Function(Map<String, dynamic> musicInfo) delayUpdateMusicInfo = _DebounceUpdateMetaInfoTools().init();
