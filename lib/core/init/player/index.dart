import 'lyric.dart' as init_lyric;
import 'play_info.dart' as init_play_info;
import 'play_progress.dart' as init_play_progress;
import 'play_status.dart' as init_play_status;
import 'player.dart' as init_player;
import 'player_event.dart' as init_player_event;
import 'preload_next_music.dart' as init_preload_next_music;
import 'prebuffer_upcoming.dart' as init_prebuffer_upcoming;
import 'watch_list.dart' as init_watch_list;

/// 初始化播放相关模块：先依次异步初始化播放器、歌词、播放信息，再注册播放状态、事件、列表监听、
/// 进度、预加载与预缓冲。顺序有依赖，不要调整。
Future<void> initPlayer(Map<String, dynamic> setting) async {
  await init_player.init(setting);
  await init_lyric.init(setting);
  await init_play_info.init(setting);
  init_play_status.init();
  init_player_event.init();
  init_watch_list.init();
  init_play_progress.init();
  init_preload_next_music.init();
  init_prebuffer_upcoming.init();
}
