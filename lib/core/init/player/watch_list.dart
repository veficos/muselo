import '../../../event/app_event.dart';
import '../../../store/player/state.dart';
import '../../../utils/tools.dart';
import '../../../utils/legacy_map.dart';
import '../../player/play_info.dart';
import '../../player/player.dart';

final Set<dynamic> _changedListIds = legacySet();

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
