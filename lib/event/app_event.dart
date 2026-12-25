import 'dart:async';
import 'event.dart';
import '../config/global_data.dart';
import '../utils/legacy_undefined.dart';

/// 应用级事件总线：播放控制、播放器状态、歌词 / 封面更新、列表变化、导航等跨模块通知。
/// 方法只是带参数的 [emit] 包装（默认在微任务中派发），事件名与方法名相同。
class AppEvent extends Event {
  void musicToggled() => emit('musicToggled');
  void setProgress(dynamic progress, [dynamic maxPlayTime = legacyUndefined]) => emit('setProgress', [progress, maxPlayTime]);
  void play() => emit('play');
  void pause() => emit('pause');
  void stop() => emit('stop');
  void error() => emit('error');
  void playerPlaying() => emit('playerPlaying');
  void playerPause() => emit('playerPause');
  void playerEnded() => emit('playerEnded');
  void playerError() => emit('playerError');
  void playerLoadstart() => emit('playerLoadstart');
  void playerEmptied() => emit('playerEmptied');
  void playerWaiting() => emit('playerWaiting');
  void picUpdated() => emit('picUpdated');
  void lyricUpdated() => emit('lyricUpdated');
  /// 「我的列表」中 [ids] 这些列表的歌曲变化；空列表不发。
  void myListMusicUpdate(List<dynamic> ids) {
    if (ids.isEmpty) return;
    emit('myListMusicUpdate', [ids]);
  }

  void searchTypeChanged(String type) => emit('searchTypeChanged', [type]);

  /// 由 core/common 注入：读取当前导航 id、切换导航。用注入而非 import 以避免循环依赖。
  String Function()? getNavActiveId;
  void Function(String id)? setNavActiveIdFn;

  /// 在收藏页定位到正在播放的歌曲。不在收藏页时先切过去，并记下待定位标记，等 200ms 页面建好后再发事件。
  void jumpListPosition() {
    if (getNavActiveId?.call() == 'nav_love') {
      emit('jumpListPosition');
    } else {
      muselo.jumpMyListPosition = true;
      setNavActiveIdFn?.call('nav_love');
      Timer(const Duration(milliseconds: 200), () => emit('jumpListPosition'));
    }
  }

  /// 再次点按已选中的标签（iOS 标签栏行为）：标签内推入了二级页（设置的分页、收藏中打开的列表）时退回该标签首屏；
  /// 已在首屏时把主列表滚回顶部。
  ///
  /// 先同步发出 `navTabReselected`（参数为 [TabReselect]），有二级页的视图关闭二级页后把 [TabReselect.handled] 置为 true；
  /// 没有人处理时再同步发出 `navTabScrollToTop`，由标签页容器滚回顶部。
  void navTabReselected(String id) {
    final r = TabReselect(id);
    emitSync('navTabReselected', [r]);
    if (!r.handled) emitSync('navTabScrollToTop', [id]);
  }

  /// 手机上要打开的设置二级页（如空状态中的「添加平台源」）。设置页可能尚未创建（标签页懒加载），
  /// 所以先记在这里，设置页创建时用 [takePendingSettingScreen] 取走；已创建的设置页则监听 `openSettingScreen` 直接打开。
  String? pendingSettingScreen;
  /// 请求打开设置二级页 [id]，见 [pendingSettingScreen]。
  void openSettingScreen(String id) {
    pendingSettingScreen = id;
    emitSync('openSettingScreen', [id]);
  }

  /// 取走并清空待打开的设置二级页。
  String? takePendingSettingScreen() {
    final id = pendingSettingScreen;
    pendingSettingScreen = null;
    return id;
  }

  void changeLoveListVisible(bool visible) => emit('changeLoveListVisible', [visible]);
  void showSonglistTagList(String source, String activeId, [bool edit = false]) => emit('showSonglistTagList', [source, activeId, edit]);
  void hideSonglistTagList() => emit('hideSonglistTagList');
  void songlistTagInfoChange(String name, String id) => emit('songlistTagInfoChange', [name, id]);
}

/// 全局应用事件总线。
final appEvent = AppEvent();

/// [AppEvent.navTabReselected] 的请求对象：处理者把 [handled] 置为 true 表示已退回首屏，不需要再滚动。
class TabReselect {
  final String id;
  bool handled = false;
  TabReselect(this.id);
}
