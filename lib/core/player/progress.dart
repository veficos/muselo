import '../../store/player/action.dart' as player_actions;

/// 设置当前播放时间（秒）。
void setNowPlayTime(dynamic time) => player_actions.setNowPlayTime(time);

/// 设置总时长（秒）。
void setMaxplayTime(dynamic time) => player_actions.setMaxplayTime(time);

/// 同时设置当前时间与总时长（秒）。
void setProgress(dynamic currentTime, dynamic totalTime) =>
    player_actions.setProgress(currentTime, totalTime);
