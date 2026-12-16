import '../../store/player/action.dart' as player_actions;

void setNowPlayTime(dynamic time) => player_actions.setNowPlayTime(time);

void setMaxplayTime(dynamic time) => player_actions.setMaxplayTime(time);

void setProgress(dynamic currentTime, dynamic totalTime) =>
    player_actions.setProgress(currentTime, totalTime);
