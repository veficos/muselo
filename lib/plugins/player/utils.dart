import '../../utils/native_modules/background_timer.dart';
import 'dart:async';
import 'dart:io';

import '../../config/global_data.dart';
import '../../lang/i18n.dart';
import '../../utils/fs.dart';
import '../../utils/tools.dart';
import '../../utils/legacy_undefined.dart';
import 'play_list.dart' as play_list;
import 'track_player.dart';

export 'hook.dart' show BufferProgressBuilder;
export 'play_list.dart' show updateMetaData, initTrackInfo;

final _emptyIdRxp = RegExp(r'//default$');
final _tempIdRxp = RegExp(r'//default$|//default//restorePlay$');

bool isEmpty([String? trackId]) {
  trackId ??= muselo.playerTrackId;
  return trackId.isEmpty || _emptyIdRxp.hasMatch(trackId);
}

bool isTempId([String? trackId]) {
  trackId ??= muselo.playerTrackId;
  return trackId.isEmpty || _tempIdRxp.hasMatch(trackId);
}

/// 防抖播放：第一次立即执行，500ms 内的后续调用合并到 800ms 后执行
final void Function(Map<String, dynamic>, dynamic, dynamic) _playMusic = (() {
  Timer? delayTimer;
  var isDelayRun = false;
  Timer? timer;
  Map<String, dynamic>? musicInfo0;
  dynamic url0 = '';
  dynamic time0 = 0;
  const delay = Duration(milliseconds: 800);
  void fn(Map<String, dynamic> musicInfo, dynamic url, dynamic time) => play_list.playMusic(musicInfo, url, time);
  return (Map<String, dynamic> musicInfo, dynamic url, dynamic time) {
    musicInfo0 = musicInfo;
    url0 = url;
    time0 = time;
    timer?.cancel();
    timer = null;
    if (isDelayRun) {
      delayTimer?.cancel();
      delayTimer = null;
      timer = backgroundTimeout(delay, () {
        timer = null;
        final m = musicInfo0!;
        final u = url0;
        final t = time0;
        musicInfo0 = null;
        url0 = '';
        time0 = 0;
        isDelayRun = false;
        fn(m, u, t);
      });
    } else {
      isDelayRun = true;
      fn(musicInfo, url, time);
      delayTimer = backgroundTimeout(const Duration(milliseconds: 500), () {
        delayTimer = null;
        isDelayRun = false;
      });
    }
  };
})();

/// musicInfo: Muselo.Player.PlayMusic；[duration] 实为起始播放时间（秒），缺省为 0
void setResource(Map<String, dynamic> musicInfo, dynamic url, [dynamic duration = legacyUndefined]) {
  _playMusic(musicInfo, url, legacyNullish(duration) ? 0 : duration);
}

Future<void> setPlay() => trackPlayer.play();
Future<double> getPosition() => trackPlayer.getPosition();
Future<double> getDuration() => trackPlayer.getDuration();
/// [setStop] 主动跳到静音占位曲时置位：这次换曲不是播完，不能当作 ended 触发下一曲。
/// 下一次换到真实曲目时清除。
bool stopSkipPending = false;

Future<void> setStop() async {
  await trackPlayer.stop();
  if (!isEmpty()) {
    stopSkipPending = true;
    await trackPlayer.skipToNext();
  }
}

Future<void> setPause() => trackPlayer.pause();

/// [time] 单位秒
Future<void> setCurrentTime(dynamic time) async => trackPlayer.seekTo(time);
Future<void> setVolume(dynamic num) => trackPlayer.setVolume(num);
Future<void> setPlaybackRate(dynamic num) => trackPlayer.setRate(num);

/// titles: {title?, artist?, album?, lyric?}
Future<void> updateNowPlayingTitles(Map<String, dynamic> titles) => trackPlayer.updateNowPlayingTitles(titles);

Future<void> resetPlay() async {
  await Future.wait([setPause(), setCurrentTime(0)]);
}

Future<bool> isCached(String url) => trackPlayer.isCached(url);

/// 返回字节数
Future<int> getCacheSize() => trackPlayer.getCacheSize();
Future<void> clearCache() => trackPlayer.clearCache();

Future<void> migratePlayerCache() async {
  if (Platform.isAndroid) {
    // 旧版 ExoPlayer（Media3 SimpleCache）的播放缓存，mpv 引擎读不了，删除一次即可。
    final legacy = Directory('$privateStorageDirectoryPath/TrackPlayer');
    try {
      if (await legacy.exists()) await legacy.delete(recursive: true);
    } catch (_) {}
    return;
  }
  final newCachePath = '$privateStorageDirectoryPath/TrackPlayer';
  if (await existsFile(newCachePath)) return;
  final oldCachePath = '$temporaryDirectoryPath/TrackPlayer';
  if (!await existsFile(oldCachePath)) return;
  Timer? timeout = backgroundTimeout(const Duration(seconds: 2), () => toast(i18n.t('player_cache_migrating'), 'long'));
  try {
    await moveFile(oldCachePath, newCachePath);
  } finally {
    timeout.cancel();
  }
}

Future<void> destroy() async {
  if (muselo.playerStatus.isIniting || !muselo.playerStatus.isInitialized) return;
  await trackPlayer.destroy();
  muselo.playerStatus.isInitialized = false;
}

/// 'None' | 'Ready' | 'Playing' | 'Paused' | 'Stopped' | 'Buffering' | 'Connecting'
typedef PlayStatus = String;

String _stateName(TPState s) {
  switch (s) {
    case TPState.ready:
      return 'Ready';
    case TPState.playing:
      return 'Playing';
    case TPState.paused:
      return 'Paused';
    case TPState.stopped:
      return 'Stopped';
    case TPState.buffering:
      return 'Buffering';
    case TPState.connecting:
      return 'Connecting';
    case TPState.none:
      return 'None';
  }
}

Future<void Function()> onStateChange(void Function(PlayStatus state) listener) async {
  return trackPlayer.addEventListener(TPEvent.playbackState, (data) => listener(_stateName(data['state'] as TPState)));
}

Future<void> updateOptions() {
  return trackPlayer.updateOptions(
    capabilities: [
      Capability.play,
      Capability.pause,
      Capability.stop,
      Capability.seekTo,
      Capability.skipToNext,
      Capability.skipToPrevious,
    ],
    notificationCapabilities: [
      Capability.play,
      Capability.pause,
      Capability.stop,
      Capability.skipToNext,
      Capability.skipToPrevious,
    ],
    compactCapabilities: [
      Capability.play,
      Capability.pause,
      Capability.stop,
      Capability.skipToNext,
    ],
  );
}
