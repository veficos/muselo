import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../../utils/native_modules/background_timer.dart';
import 'dart:async';

import '../../../config/global_data.dart';
import '../../../event/app_event.dart';
import '../../../lang/i18n.dart';
import '../../../plugins/player/utils.dart' show getPosition, isEmpty, setStop;
import '../../../store/player/state.dart';
import '../../../utils/tools.dart';
import '../../player/play_status.dart';
import '../../player/player.dart';
import '../../player/progress.dart';

void init() {
  var retryNum = 0;
  dynamic prevTimeoutId;

  /// 上次因出错刷新地址的时间。暂停很久后继续播放、地址在中途过期也会出错：
  /// 距上次刷新已经播放了一段时间时重新计数，不因为同一首歌之前刷新过两次就直接放弃、跳到下一首。
  DateTime? lastRetryAt;
  const retryWindow = Duration(minutes: 2);

  Timer? loadingTimeout;
  Timer? delayNextTimeout;

  void clearLoadingTimeout() {
    loadingTimeout?.cancel();
    loadingTimeout = null;
  }

  void startLoadingTimeout() {
    clearLoadingTimeout();
    loadingTimeout = backgroundTimeout(const Duration(milliseconds: 25000), () {
      loadingTimeout = null;
      if (legacyJsonEqual(prevTimeoutId, playerState.musicInfo['id'])) {
        prevTimeoutId = null;
        playNext(true);
      } else {
        prevTimeoutId = playerState.musicInfo['id'];
        final m = playerState.playMusicInfo['musicInfo'] as Map<String, dynamic>?;
        if (m != null) setMusicUrl(m, true);
      }
    });
  }

  void clearDelayNextTimeout() {
    delayNextTimeout?.cancel();
    delayNextTimeout = null;
  }

  void addDelayNextTimeout() {
    clearDelayNextTimeout();
    delayNextTimeout = backgroundTimeout(const Duration(milliseconds: 5000), () {
      delayNextTimeout = null;
      if (muselo.isPlayedStop) {
        setStatusText('');
        return;
      }
      playNext(true);
    });
  }

  void handleLoadstart() {
    if (muselo.isPlayedStop || !playerState.isPlay) return;
    startLoadingTimeout();
    setStatusText(i18n.t('player__loading'));
  }

  void handlePlaying() {
    setStatusText('');
    clearLoadingTimeout();
  }

  void handleEmpied() {
    clearDelayNextTimeout();
    clearLoadingTimeout();
  }

  void handleWating() {
    setStatusText(i18n.t('player__buffering'));
  }

  // 缓冲中被暂停：不再显示「缓冲中」（迷你播放器据此停止转圈）。
  void handlePause() {
    if (playerState.statusText == i18n.t('player__buffering')) setStatusText('');
  }

  void handleError() {
    if (!legacyTruthy(playerState.musicInfo['id'])) return;
    clearLoadingTimeout();
    if (muselo.isPlayedStop) return;
    final musicInfo = playerState.playMusicInfo['musicInfo'] as Map<String, dynamic>?;
    final last = lastRetryAt;
    if (last != null && DateTime.now().difference(last) > retryWindow) retryNum = 0;
    if (musicInfo != null && retryNum < 2) {
      getPosition().then((position) {
        if (position > 0) setNowPlayTime(position);
      }).whenComplete(() {
        final cur = playerState.playMusicInfo['musicInfo'] as Map<String, dynamic>?;
        if (!identical(cur, musicInfo)) return;
        retryNum++;
        lastRetryAt = DateTime.now();
        setMusicUrl(cur!, true);
        setStatusText(i18n.t('player__refresh_url'));
      });
      return;
    }
    if (!isEmpty()) setStop();

    if (isActive()) {
      setStatusText(i18n.t('player__error'));
      Timer.run(addDelayNextTimeout);
    } else {
      // ignore: avoid_print
      print('error skip to next');
      playNext(true);
    }
  }

  void handleSetPlayInfo() {
    retryNum = 0;
    lastRetryAt = null;
    prevTimeoutId = null;
    clearDelayNextTimeout();
    clearLoadingTimeout();
  }

  appEvent.on('playerLoadstart', handleLoadstart);
  appEvent.on('playerPlaying', handlePlaying);
  appEvent.on('playerWaiting', handleWating);
  appEvent.on('playerPause', handlePause);
  appEvent.on('playerEmptied', handleEmpied);
  appEvent.on('playerError', handleError);
  appEvent.on('musicToggled', handleSetPlayInfo);
}
