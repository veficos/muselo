import '../../store/player/action.dart' as player_actions;
import '../../store/player/state.dart';

void setIsPlay(bool val) {
  if (playerState.isPlay == val) return;
  player_actions.setIsPlay(val);
}

void setStatusText(String val) {
  if (playerState.statusText == val) return;
  player_actions.setStatusText(val);
}
