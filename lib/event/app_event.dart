import 'dart:async';
import 'event.dart';
import '../config/global_data.dart';
import '../utils/legacy_undefined.dart';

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
  void myListMusicUpdate(List<dynamic> ids) {
    if (ids.isEmpty) return;
    emit('myListMusicUpdate', [ids]);
  }

  void searchTypeChanged(String type) => emit('searchTypeChanged', [type]);

  /// 由 core/common 注入：获取当前导航 id 与切换导航
  String Function()? getNavActiveId;
  void Function(String id)? setNavActiveIdFn;

  void jumpListPosition() {
    if (getNavActiveId?.call() == 'nav_love') {
      emit('jumpListPosition');
    } else {
      muselo.jumpMyListPosition = true;
      setNavActiveIdFn?.call('nav_love');
      Timer(const Duration(milliseconds: 200), () => emit('jumpListPosition'));
    }
  }

  /// 再次点按已选中的标签（iOS 标签栏行为）：标签里推入了二级页（设置的分页、收藏里打开的列表）时
  /// 退回该标签的首屏；已在首屏时把主列表滚回顶部。
  ///
  /// 先同步发出 `navTabReselected`（参数为 [TabReselect]），有二级页的视图关掉二级页后把
  /// [TabReselect.handled] 置为 true；没人处理时再发 `navTabScrollToTop`，由标签页容器滚回顶部。
  void navTabReselected(String id) {
    final r = TabReselect(id);
    emitSync('navTabReselected', [r]);
    if (!r.handled) emitSync('navTabScrollToTop', [id]);
  }

  /// 手机上打开设置的某个二级页（如空状态里的「添加平台源」）。设置页可能还没创建（标签页懒加载），
  /// 先记在 [pendingSettingScreen]，设置页创建时取走；已创建的设置页监听 `openSettingScreen` 直接打开。
  String? pendingSettingScreen;
  void openSettingScreen(String id) {
    pendingSettingScreen = id;
    emitSync('openSettingScreen', [id]);
  }

  /// 取走待打开的设置二级页。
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

final appEvent = AppEvent();

/// [AppEvent.navTabReselected] 的请求：处理者把 [handled] 置为 true 表示已退回首屏，不再滚动。
class TabReselect {
  final String id;
  bool handled = false;
  TabReselect(this.id);
}
