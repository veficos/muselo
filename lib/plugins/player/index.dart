import '../../config/global_data.dart';
import 'track_player.dart';
import 'utils.dart';

export 'service.dart' show resyncPlaybackState;
export 'hook.dart' show BufferProgressBuilder;
export 'utils.dart'
    show
        setVolume,
        setPlaybackRate,
        setResource,
        setPause,
        setPlay,
        setCurrentTime,
        getDuration,
        setStop,
        resetPlay,
        getPosition,
        updateMetaData,
        onStateChange,
        isEmpty,
        initTrackInfo;

/// cacheSize 单位：MB（与设置 player.cacheSize 一致），换算成字节作为 setupPlayer 的 maxCacheSize（0 表示不缓存）
Future<void> initial({
  required dynamic volume,
  required dynamic playRate,
  required num cacheSize,
  required bool isHandleAudioFocus,
  required bool isEnableAudioOffload,
}) async {
  if (muselo.playerStatus.isIniting || muselo.playerStatus.isInitialized) return;
  muselo.playerStatus.isIniting = true;
  // ignore: avoid_print
  print('Cache Size ${cacheSize * 1024}');
  await migratePlayerCache();
  await trackPlayer.setupPlayer(
    maxCacheSize: _cacheBytes(cacheSize),
    handleAudioFocus: isHandleAudioFocus,
    audioOffload: isEnableAudioOffload,
  );
  muselo.playerStatus.isInitialized = true;
  muselo.playerStatus.isIniting = false;
  await updateOptions();
  await setVolume(volume);
  await setPlaybackRate(playRate);
}

bool isInitialized() => muselo.playerStatus.isInitialized;

int _cacheBytes(num megabytes) {
  final kilobytes = megabytes.toDouble() * 1024;
  final bytes = kilobytes * 1024;
  if (bytes.isNaN) return 0;
  if (bytes >= 9223372036854775808.0) return 0x7fffffffffffffff;
  if (bytes <= -9223372036854775808.0) return -0x7fffffffffffffff - 1;
  return bytes.truncate();
}
