import '../../store/player/action.dart' as player_actions;
import '../../store/player/state.dart';

/// 更新播放中状态，值不变时不通知。
void setIsPlay(bool val) {
  if (playerState.isPlay == val) return;
  player_actions.setIsPlay(val);
}

/// 更新播放状态文字（缓冲中、出错等），值不变时不通知。
void setStatusText(String val) {
  if (playerState.statusText == val) return;
  player_actions.setStatusText(val);
}
