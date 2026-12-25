import '../../../config/constant.dart' show ListIds;
import '../../../event/app_event.dart';
import '../../../navigation/navigation.dart' show popToHomeScreen;
import '../../../store/list/state.dart';
import '../../../store/player/state.dart';

/// 正在播放的歌是否来自收藏里的某个列表（通常就是「播放列表」），可以在列表中定位到它。
bool canShowPlayingInList() {
  final listId = playerState.playMusicInfoListId;
  if (listId == null || listId == ListIds.download) return false;
  return listState.allList.any((l) => l['id'] == listId);
}

/// 「在列表中查看」：关掉首页之上的页面（播放详情、歌单详情…），切到收藏页打开正在播放的列表并滚到当前歌曲。
/// 播放详情页歌名、播放队列面板与迷你播放器长按共用。
Future<void> showPlayingInList() async {
  if (!canShowPlayingInList()) return;
  await popToHomeScreen();
  appEvent.jumpListPosition();
}
