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

  void changeLoveListVisible(bool visible) => emit('changeLoveListVisible', [visible]);
  void showSonglistTagList(String source, String activeId, [bool edit = false]) => emit('showSonglistTagList', [source, activeId, edit]);
  void hideSonglistTagList() => emit('hideSonglistTagList');
  void songlistTagInfoChange(String name, String id) => emit('songlistTagInfoChange', [name, id]);
}

final appEvent = AppEvent();
