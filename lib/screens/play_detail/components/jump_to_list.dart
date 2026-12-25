import '../../../config/constant.dart' show ListIds;
import '../../../event/app_event.dart';
import '../../../navigation/navigation.dart' show popToHomeScreen;
import '../../../store/list/state.dart';
import '../../../store/player/state.dart';

/// 正在播放的歌曲是否来自「我的列表」中的某个列表（下载列表除外），即能否在列表中定位到它。
bool canShowPlayingInList() {
  final listId = playerState.playMusicInfoListId;
  if (listId == null || listId == ListIds.download) return false;
  return listState.allList.any((l) => l['id'] == listId);
}

/// 「在列表中查看」：弹出首页之上的所有页面，再通过 [appEvent] 让收藏页打开正在播放的列表并滚动到当前歌曲。
/// 播放详情页歌名、播放队列面板和迷你播放器长按共用；不满足 [canShowPlayingInList] 时什么都不做。
Future<void> showPlayingInList() async {
  if (!canShowPlayingInList()) return;
  await popToHomeScreen();
  appEvent.jumpListPosition();
}
