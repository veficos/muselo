import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../config/global_data.dart';
import '../../core/common.dart';
import '../../core/player/player.dart';
import '../../event/app_event.dart';
import '../../utils/native_modules/timing.dart';
import 'play_list.dart';
import 'track_player.dart';
import 'utils.dart';

bool _isInitialized = false;
const _playbackServiceChannel = MethodChannel('com.muselo.app/playbackService');

/// 销毁播放器并退出
Future<void> _handleExitApp(String reason) async {
  muselo.isPlayedStop = false;
  exitApp(reason);
}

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
      // setStop 主动换到占位曲（换歌、取链前）不是播完，不触发下一曲。
      if (stopSkipPending) {
        stopSkipPending = false;
      } else {
        appEvent.playerEnded();
      }
      appEvent.playerEmptied();
    } else {
      stopSkipPending = false;
      // 新曲的 playing / buffering 可能早于 trackId 更新到达而被上面的闸门挡掉，这里补发。
      resyncPlaybackState();
    }
  });
  _isInitialized = true;
}

TPState? _lastState;

/// 取链结束或换到真实曲目后补发最近一次播放状态：取链期间被忽略的状态不会再重发，
/// 不补发时界面会一直停在「获取链接中」。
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

/// 注册播放服务的事件监听（只注册一次）：Android 先请求原生播放服务（`register`），
/// 待其回调 `start` 后在 headless task 中注册；其他平台直接注册。
void registerPlaybackService() {
  if (muselo.playerStatus.isRegisteredService) return;
  // ignore: avoid_print
  print('handle registerPlaybackService...');
  if (Platform.isAndroid) {
    _playbackServiceChannel.setMethodCallHandler((call) async {
      if (call.method != 'start') throw MissingPluginException(call.method);
      await NativeTiming.current.runHeadlessTask(
        call.arguments,
        _registerPlaybackService,
      );
      return null;
    });
    unawaited(_playbackServiceChannel.invokeMethod<void>('register'));
  } else {
    unawaited(_registerPlaybackService());
  }
  muselo.playerStatus.isRegisteredService = true;
}
