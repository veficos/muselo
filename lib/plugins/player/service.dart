import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../config/global_data.dart';
import '../../core/common.dart';
import '../../core/player/player.dart';
import '../../event/app_event.dart';
import 'play_list.dart';
import 'track_player.dart';
import 'utils.dart';

bool _isInitialized = false;
const _playbackServiceChannel = MethodChannel('com.muselo.app/playbackService');

// 退出应用前清掉定时停止标记，避免退出流程再次触发定时退出。
Future<void> _handleExitApp(String reason) async {
  muselo.isPlayedStop = false;
  exitApp(reason);
}

// 把播放器的远程控制、错误、状态和曲目切换事件接到 appEvent。
Future<void> _registerPlaybackService() async {
  if (_isInitialized) return;
  // ignore: avoid_print
  print('reg services...');
  trackPlayer.addEventListener(TPEvent.remotePlay, (_) => play());
  trackPlayer.addEventListener(TPEvent.remotePause, (_) => pause());
  trackPlayer.addEventListener(TPEvent.remoteNext, (_) => playNext());
  trackPlayer.addEventListener(TPEvent.remotePrevious, (_) => playPrev());
  trackPlayer.addEventListener(
    TPEvent.remoteStop,
    (_) => _handleExitApp('Remote Stop'),
  );

  trackPlayer.addEventListener(TPEvent.playbackError, (err) {
    // ignore: avoid_print
    print('playback-error $err');
    appEvent.error();
    appEvent.playerError();
  });

  trackPlayer.addEventListener(TPEvent.remoteSeek, (data) {
    appEvent.setProgress((data['position'] as num).toDouble());
  });

  trackPlayer.addEventListener(TPEvent.playbackState, (info) {
    _lastState = info['state'] as TPState;
    // 取链期间或停在占位轨时的状态不代表真实歌曲，先只记录，由 resyncPlaybackState 稍后补发。
    if (muselo.gettingUrlId.isNotEmpty || isTempId()) return;
    _dispatchState(_lastState!);
    if (muselo.isPlayedStop) _handleExitApp('Timeout Exit');
  });

  trackPlayer.addEventListener(TPEvent.playbackTrackChanged, (info) async {
    muselo.playerTrackId = await getCurrentTrackId() ?? '';
    if (info['track'] == null) return;
    if (muselo.isPlayedStop) {
      await _handleExitApp('Timeout Exit');
      return;
    }
    if (isEmpty()) {
      await trackPlayer.pause();
      appEvent.playerPause();
      appEvent.pause();
      // 切到了占位轨。若是 setStop 主动切过去的（换歌、取链前），不算播完，不触发下一曲。
      if (stopSkipPending) {
        stopSkipPending = false;
      } else {
        appEvent.playerEnded();
      }
      appEvent.playerEmptied();
    } else {
      stopSkipPending = false;
      // 新曲的 playing/buffering 可能先于 trackId 更新到达，被上面的过滤挡掉了，这里补发。
      resyncPlaybackState();
    }
  });
  _isInitialized = true;
}

TPState? _lastState;

/// 补发最近一次播放状态，应在取链结束或切到真实曲目后调用。
///
/// 取链期间被忽略的状态播放器不会重发，不补发的话界面会一直停在「获取链接中」。
void resyncPlaybackState() {
  final state = _lastState;
  if (state == null || muselo.gettingUrlId.isNotEmpty || isTempId()) return;
  _dispatchState(state);
}

void _dispatchState(TPState state) {
  switch (state) {
    case TPState.none:
      break;
    case TPState.ready:
    case TPState.stopped:
    case TPState.paused:
      appEvent.playerPause();
      appEvent.pause();
      break;
    case TPState.playing:
      appEvent.playerPlaying();
      appEvent.play();
      break;
    case TPState.buffering:
      appEvent.pause();
      appEvent.playerWaiting();
      break;
    case TPState.connecting:
      appEvent.playerLoadstart();
      break;
  }
}

/// 注册播放服务的事件监听，只会注册一次。
///
/// Android 先通过 MethodChannel 请求原生播放服务（`register`），等原生回调 `start`（服务已配置好）再注册；
/// 其他平台直接注册。
void registerPlaybackService() {
  if (muselo.playerStatus.isRegisteredService) return;
  // ignore: avoid_print
  print('handle registerPlaybackService...');
  if (Platform.isAndroid) {
    _playbackServiceChannel.setMethodCallHandler((call) async {
      if (call.method != 'start') throw MissingPluginException(call.method);
      await _registerPlaybackService();
      return null;
    });
    unawaited(_playbackServiceChannel.invokeMethod<void>('register'));
  } else {
    unawaited(_registerPlaybackService());
  }
  muselo.playerStatus.isRegisteredService = true;
}
