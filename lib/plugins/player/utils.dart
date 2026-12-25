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

// 播放器的对外操作封装：换曲防抖、停止、缓存、状态订阅与通知栏按钮配置。

final _emptyIdRxp = RegExp(r'//default$');
final _tempIdRxp = RegExp(r'//default$|//default//restorePlay$');

/// [trackId]（默认取当前曲目）是否为空或静音占位轨，即当前没有真实歌曲在播。
bool isEmpty([String? trackId]) {
  trackId ??= muselo.playerTrackId;
  return trackId.isEmpty || _emptyIdRxp.hasMatch(trackId);
}

/// 与 [isEmpty] 类似，但也把恢复播放用的 `//default//restorePlay` 临时轨算在内。
bool isTempId([String? trackId]) {
  trackId ??= muselo.playerTrackId;
  return trackId.isEmpty || _tempIdRxp.hasMatch(trackId);
}

// 换曲防抖：首次调用立即执行；500ms 内再次调用则取消前面的等待，只在最后一次调用 800ms 后执行。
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

/// 用 [url] 播放 [musicInfo]，经过换曲防抖。
///
/// [duration] 名不副实，实际是起始播放位置（秒），缺省为 0。
void setResource(Map<String, dynamic> musicInfo, dynamic url, [dynamic duration = legacyUndefined]) {
  _playMusic(musicInfo, url, legacyNullish(duration) ? 0 : duration);
}

Future<void> setPlay() => trackPlayer.play();
Future<double> getPosition() => trackPlayer.getPosition();
Future<double> getDuration() => trackPlayer.getDuration();

/// [setStop] 主动跳到静音占位轨时置位：这次换曲不是播完，不能当作 ended 去触发下一曲。
/// 播放服务在处理这次曲目切换或下次切到真实曲目时清除。
bool stopSkipPending = false;

/// 停止播放，并在当前是真实曲目时切到其后的静音占位轨。
Future<void> setStop() async {
  await trackPlayer.stop();
  if (!isEmpty()) {
    stopSkipPending = true;
    await trackPlayer.skipToNext();
  }
}

Future<void> setPause() => trackPlayer.pause();

/// 跳转到 [time] 秒。
Future<void> setCurrentTime(dynamic time) async => trackPlayer.seekTo(time);
Future<void> setVolume(dynamic num) => trackPlayer.setVolume(num);
Future<void> setPlaybackRate(dynamic num) => trackPlayer.setRate(num);

/// 只更新通知栏的文字字段，[titles] 为 {title?, artist?, album?, lyric?}。
Future<void> updateNowPlayingTitles(Map<String, dynamic> titles) => trackPlayer.updateNowPlayingTitles(titles);

Future<void> resetPlay() async {
  await Future.wait([setPause(), setCurrentTime(0)]);
}

Future<bool> isCached(String url) => trackPlayer.isCached(url);

/// 播放缓存大小，单位字节。
Future<int> getCacheSize() => trackPlayer.getCacheSize();
Future<void> clearCache() => trackPlayer.clearCache();

/// 处理旧版本遗留的播放缓存，在播放器初始化前调用。
///
/// Android：删除旧 ExoPlayer 缓存。其他平台：把缓存从临时目录搬到私有目录，超过 2 秒时提示用户正在迁移。
Future<void> migratePlayerCache() async {
  if (Platform.isAndroid) {
    // 旧版 ExoPlayer（Media3 SimpleCache）的缓存 mpv 引擎读不了，直接删除。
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

/// 销毁播放器；初始化进行中或尚未初始化时不做任何事。
Future<void> destroy() async {
  if (muselo.playerStatus.isIniting || !muselo.playerStatus.isInitialized) return;
  await trackPlayer.destroy();
  muselo.playerStatus.isInitialized = false;
}

/// 字符串形式的播放状态：'None' | 'Ready' | 'Playing' | 'Paused' | 'Stopped' | 'Buffering' | 'Connecting'。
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

/// 订阅播放状态变化，返回取消订阅的函数。
Future<void Function()> onStateChange(void Function(PlayStatus state) listener) async {
  return trackPlayer.addEventListener(TPEvent.playbackState, (data) => listener(_stateName(data['state'] as TPState)));
}

/// 配置系统媒体控制：全部操作可用，通知栏不显示 seek，紧凑视图显示播放/暂停/停止/下一首。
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
