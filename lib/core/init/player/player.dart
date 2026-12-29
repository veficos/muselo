import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../config/global_data.dart';
import '../../../config/constant.dart' show MusicToggleMode;
import '../../../event/app_event.dart';
import '../../../event/state_event.dart';
import '../../../lang/i18n.dart';
import '../../../plugins/player/play_list.dart' show delayUpdateMusicInfo;
import '../../../plugins/player/utils.dart' show setStop;
import '../../../store/player/state.dart';
import '../../../store/setting/state.dart';
import '../../player/play_status.dart';
import '../../player/played_list.dart';
import '../../player/shuffle_rounds.dart';
import '../../player/player.dart';

/// 把播放器事件接到播放状态：播放/暂停/停止/结束更新状态，结束后自动下一首；切换播放模式时重置已播放列表。
Future<void> init(Map<String, dynamic> setting) async {
  void setPlayStatus() {
    setIsPlay(true);
  }

  void setPauseStatus() {
    setIsPlay(false);
    // 定时退出到点且设置为「播完当前歌曲再退出」时，暂停后不再继续
    if (muselo.isPlayedStop) pause();
  }

  void handleEnded() {
    if (muselo.isPlayedStop) {
      setStatusText(i18n.t('player__end'));
      return;
    }
    appEvent.setProgress(0);
    setStatusText(i18n.t('player__end'));
    playNext(true);
  }

  void setStopStatus() {
    setIsPlay(false);
    setStatusText('');
    setStop();
  }

  void updatePic() {
    if (!legacyTruthy(settingState.setting['player.isShowNotificationImage'])) return;
    if (playerState.playMusicInfo['musicInfo'] != null && playerState.musicInfo['pic'] != null) {
      delayUpdateMusicInfo(playerState.musicInfo);
    }
  }

  void handleConfigUpdated(List<String> keys, Map<String, dynamic> settings) {
    if (keys.contains('player.togglePlayMethod')) {
      final newValue = settings['player.togglePlayMethod'];
      if (playerState.playedList.isNotEmpty) clearPlayedList();
      final playMusicInfo = playerState.playMusicInfo;
      if (isRandomToggleMode(newValue) && playMusicInfo['musicInfo'] != null && playMusicInfo['isTempPlay'] != true) {
        addPlayedList({...playMusicInfo});
        // 切到假随机（每轮不重复）时，正在播放的歌曲算作本轮已播放
        if (newValue == MusicToggleMode.shuffle) {
          ShuffleRounds.instance.markPlayed(playMusicInfo['listId'], (playMusicInfo['musicInfo'] as Map?)?['id']);
        }
      }
    }
  }

  appEvent.on('play', setPlayStatus);
  appEvent.on('pause', setPauseStatus);
  appEvent.on('error', setPauseStatus);
  appEvent.on('stop', setStopStatus);
  appEvent.on('playerEnded', handleEnded);
  appEvent.on('picUpdated', updatePic);
  stateEvent.on('configUpdated', handleConfigUpdated);
}
