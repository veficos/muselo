import '../../utils/native_modules/background_timer.dart';
import 'dart:async';

import '../../config/global_data.dart';
import '../../config/legacy_values.dart';
import '../../store/player/state.dart';
import '../../store/setting/state.dart';
import '../common.dart';

typedef TimeoutHook = void Function(int time, bool isPlayedStop);

class _TimeoutTools {
  Timer? bgTimeout;
  Timer? timeout;
  final Stopwatch _sw = Stopwatch()..start();
  int startTime = 0;
  int time = -1;
  final List<TimeoutHook> timeHooks = [];

  void exit() {
    if (legacyTruthy(settingState.setting['player.timeoutExitPlayed']) &&
        playerState.isPlay) {
      muselo.isPlayedStop = true;
      callHooks();
    } else {
      exitApp('Timeout Exit');
    }
  }

  int getTime() {
    final t = time - ((_sw.elapsedMilliseconds - startTime) / 1000).round();
    return t < -1 ? -1 : t;
  }

  void callHooks() {
    final t = getTime();
    for (final hook in List<TimeoutHook>.from(timeHooks)) {
      hook(t, muselo.isPlayedStop);
    }
  }

  void clearTimeout() {
    if (bgTimeout == null) return;
    bgTimeout!.cancel();
    timeout?.cancel();
    bgTimeout = null;
    timeout = null;
    time = -1;
    callHooks();
  }

  void start(int t) {
    clearTimeout();
    time = t;
    startTime = _sw.elapsedMilliseconds;
    bgTimeout = backgroundTimeout(Duration(seconds: t), () {
      clearTimeout();
      exit();
    });
    timeout = Timer.periodic(const Duration(seconds: 1), (_) => callHooks());
  }

  void addTimeHook(TimeoutHook hook) {
    timeHooks.add(hook);
    hook(getTime(), muselo.isPlayedStop);
  }

  void removeTimeHook(TimeoutHook hook) => timeHooks.remove(hook);
}

final _timeoutTools = _TimeoutTools();

/// [time] 单位：秒
void startTimeoutExit(int time) => _timeoutTools.start(time);

void stopTimeoutExit() => _timeoutTools.clearTimeout();

int getTimeoutExitTime() => _timeoutTools.time;

/// 返回取消函数
void Function() onTimeUpdate(TimeoutHook handler) {
  _timeoutTools.addTimeHook(handler);
  return () => _timeoutTools.removeTimeHook(handler);
}

void cancelTimeoutExit() {
  muselo.isPlayedStop = false;
  _timeoutTools.callHooks();
}
