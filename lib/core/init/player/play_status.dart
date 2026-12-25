import '../../../event/app_event.dart';
import '../../../plugins/player/utils.dart' show updateMetaData;
import '../../../store/player/state.dart';

/// 监听 play / pause / stop，播放状态真正变化时刷新媒体通知（updateMetaData）。返回一个立即刷新一次的函数。
Future<void> Function() init() {
  final buttons = {
    'empty': true,
    'collect': false,
    'play': false,
    'prev': true,
    'next': true,
    'lrc': false,
    'lockLrc': false,
  };
  void setButtons() {
    if (playerState.playMusicInfo['musicInfo'] == null) return;
    updateMetaData(playerState.musicInfo, playerState.isPlay);
  }

  void handlePlay() {
    if (buttons['play'] == true) return;
    buttons['play'] = true;
    setButtons();
  }

  void handlePause() {
    if (buttons['play'] != true) return;
    buttons['play'] = false;
    setButtons();
  }

  appEvent.on('play', handlePlay);
  appEvent.on('pause', handlePause);
  appEvent.on('stop', handlePause);

  return () async => setButtons();
}
