import '../../../utils/native_modules/background_timer.dart';
import '../../../config/legacy_values.dart' show legacyTruthy;
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';

import '../../../utils/legacy_string.dart';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/native_modules/app_state.dart';

import '../../../event/app_event.dart';
import '../../../event/state_event.dart';
import '../../../plugins/player/utils.dart' show setCurrentTime, getDuration, getPosition;
import '../../../store/player/state.dart';
import '../../../store/setting/state.dart';
import '../../../utils/common.dart';
import '../../../utils/data.dart';
import '../../../utils/native_modules/utils.dart' show onScreenStateChange;
import '../../../utils/tools.dart' show throttleBackgroundTimer;
import '../../list.dart';
import '../../player/progress.dart';

Map<String, dynamic> _buildPlayInfo() => {
      'time': playerState.nowPlayTime,
      'maxTime': playerState.maxPlayTime,
      'listId': legacyProperty(playerState.playMusicInfo, 'listId'),
      'index': playerState.playIndex,
    };

final _delaySavePlayInfo = throttleBackgroundTimer((_) {
  savePlayInfo(_buildPlayInfo());
}, 2000);

class _AppLifecycleObserver with WidgetsBindingObserver {
  final void Function(AppLifecycleState state) onChange;
  _AppLifecycleObserver(this.onChange);
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => onChange(state);
}

void init() {
  Timer? updateTimeout;
  var isScreenOn = true;

  void getCurrentTime() {
    final id = legacyProperty(playerState.musicInfo, 'id');
    getPosition().then((position) {
      if (!legacyTruthy(position) || !legacyJsonEqual(id, legacyProperty(playerState.musicInfo, 'id'))) return;
      setNowPlayTime(position);
      if (!playerState.isPlay) return;

      if (legacyTruthy(settingState.setting['player.isSavePlayTime']) && !legacyTruthy(playerState.playMusicInfo['isTempPlay']) && isScreenOn) {
        _delaySavePlayInfo();
      }
    });
  }

  Future<void> getMaxTime() async {
    setMaxplayTime(await getDuration());
    final m = legacyProperty(playerState.playMusicInfo, 'musicInfo');
    if (legacyTruthy(m) && _hasSource(m) && !legacyTruthy(legacyProperty(m, 'interval'))) {
      final listId = legacyProperty(playerState.playMusicInfo, 'listId');
      if (legacyTruthy(listId)) {
        updateListMusics([
          {
            'id': listId,
            'musicInfo': {...legacySongCopy(m), 'interval': formatPlayTime2(playerState.maxPlayTime)},
          }
        ]);
      }
    }
  }

  void clearUpdateTimeout() {
    updateTimeout?.cancel();
    updateTimeout = null;
  }

  void startUpdateTimeout() {
    if (!isScreenOn) return;
    clearUpdateTimeout();
    final rate = legacyJsonNumber(legacyProperty(settingState.setting, 'player.playbackRate'));
    updateTimeout = backgroundIntervalMilliseconds(1000 / rate, (_) => getCurrentTime());
    getCurrentTime();
  }

  void setProgress(dynamic time, [dynamic maxTime = legacyUndefined]) {
    if (!legacyTruthy(legacyProperty(playerState.musicInfo, 'id'))) return;
    setNowPlayTime(time);
    setCurrentTime(time);
    if (!legacyNullish(maxTime)) setMaxplayTime(maxTime);
  }

  void handlePlay() {
    getMaxTime();
    startUpdateTimeout();
  }

  void handlePause() {
    clearUpdateTimeout();
  }

  void handleStop() {
    clearUpdateTimeout();
    setNowPlayTime(0);
    setMaxplayTime(0);
  }

  void handleError() {
    clearUpdateTimeout();
  }

  void handleSetPlayInfo() {
    handlePause();
    if (!legacyTruthy(playerState.playMusicInfo['isTempPlay'])) {
      savePlayInfo(_buildPlayInfo());
    }
  }

  void handleConfigUpdated(List<String> keys, Map<String, dynamic> settings) {
    if (keys.contains('player.playbackRate')) startUpdateTimeout();
  }

  void handleScreenStateChanged(String state) {
    isScreenOn = state == 'ON';
    if (isScreenOn) {
      if (playerState.isPlay) startUpdateTimeout();
    } else {
      clearUpdateTimeout();
    }
  }

  if (defaultTargetPlatform == TargetPlatform.android) {
    nativeAppState.addChangeListener((state) {
      if (state == 'active' && !isScreenOn) handleScreenStateChanged('ON');
    });
  } else {
    WidgetsBinding.instance.addObserver(_AppLifecycleObserver((state) {
      if (state == AppLifecycleState.resumed && !isScreenOn) handleScreenStateChanged('ON');
    }));
  }

  appEvent.on('play', handlePlay);
  appEvent.on('pause', handlePause);
  appEvent.on('stop', handleStop);
  appEvent.on('error', handleError);
  appEvent.on('setProgress', setProgress);
  appEvent.on('musicToggled', handleSetPlayInfo);
  stateEvent.on('configUpdated', handleConfigUpdated);

  onScreenStateChange(handleScreenStateChanged);
}

bool _hasSource(dynamic value) {
  if (value is Map) return value.containsKey('source');
  if (value is List) return false;
  throw ArgumentError('Right operand of in is not an object');
}
