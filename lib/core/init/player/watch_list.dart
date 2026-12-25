import '../../../event/app_event.dart';
import '../../../store/player/state.dart';
import '../../../utils/tools.dart';
import '../../../utils/legacy_map.dart';
import '../../player/play_info.dart';
import '../../player/player.dart';

/// 节流期间累积的发生变化的列表 id。
final Set<dynamic> _changedListIds = legacySet();

/// 监听「我的列表」歌曲变化：正在播放的列表变化后重新定位播放序号；当前歌曲已被移出列表时
/// （非临时播放）自动播放下一首。
void init() {
  final throttleListChange = throttleBackgroundTimer((_) {
    final isSkip = !_changedListIds.contains(playerState.playerListId) && !_changedListIds.contains(playerState.playMusicInfo['listId']);
    _changedListIds.clear();
    if (isSkip) return;

    final info = updatePlayIndex();
    if (info.playIndex < 0) {
      if (playerState.playMusicInfo['isTempPlay'] != true) playNext(true);
    }
  });

  void handleListChange(List<dynamic> listIds) {
    _changedListIds.addAll(listIds);
    throttleListChange();
  }

  appEvent.on('myListMusicUpdate', handleListChange);
}
