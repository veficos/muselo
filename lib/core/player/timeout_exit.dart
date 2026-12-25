import '../../utils/native_modules/background_timer.dart';
import 'dart:async';

import '../../config/global_data.dart';
import '../../config/legacy_values.dart';
import '../../store/player/state.dart';
import '../../store/setting/state.dart';
import '../common.dart';

// 定时退出：倒计时结束时退出应用；开启「播完当前歌曲再退出」且正在播放时，改为设置 isPlayedStop，
// 由播放流程在当前歌曲结束后停止。

/// 倒计时回调：[time] 为剩余秒数（-1 表示未计时），[isPlayedStop] 表示正在等当前歌曲播完。
typedef TimeoutHook = void Function(int time, bool isPlayedStop);

/// 倒计时状态与回调管理。用后台定时器计时，另有每秒一次的前台定时器刷新剩余时间。
class _TimeoutTools {
  Timer? bgTimeout;
  Timer? timeout;
  final Stopwatch _sw = Stopwatch()..start();
  int startTime = 0;
  int time = -1;
  final List<TimeoutHook> timeHooks = [];

  /// 倒计时到点。
  void exit() {
    if (legacyTruthy(settingState.setting['player.timeoutExitPlayed']) &&
        playerState.isPlay) {
      muselo.isPlayedStop = true;
      callHooks();
    } else {
      exitApp('Timeout Exit');
    }
  }

  /// 剩余秒数，未计时时为 -1。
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

/// 开始定时退出倒计时，[time] 单位为秒；已有倒计时会被替换。
void startTimeoutExit(int time) => _timeoutTools.start(time);

/// 取消倒计时。
void stopTimeoutExit() => _timeoutTools.clearTimeout();

/// 订阅倒计时更新（订阅时立即回调一次），返回取消订阅的函数。
void Function() onTimeUpdate(TimeoutHook handler) {
  _timeoutTools.addTimeHook(handler);
  return () => _timeoutTools.removeTimeHook(handler);
}

/// 取消「播完当前歌曲再退出」的等待状态。
void cancelTimeoutExit() {
  muselo.isPlayedStop = false;
  _timeoutTools.callHooks();
}
