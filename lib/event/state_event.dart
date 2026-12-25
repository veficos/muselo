import 'event.dart';

/// 状态变更通知总线：各 store 的 action 修改状态后通过它广播（设置、语言、主题、播放状态、列表、同步、版本、导航等），
/// UI 监听对应事件重建。事件名与方法名相同。
class StateEvent extends Event {
  void configUpdated(List<String> keys, Map<String, dynamic> setting) => emit('configUpdated', [keys, setting]);
  void languageChanged(String locale) => emit('languageChanged', [locale]);
  void fontSizeUpdated(double size) => emit('fontSizeUpdated', [size]);
  void statusbarHeightUpdated(double size) => emit('statusbarHeightUpdated', [size]);
  void apiSourceUpdated(dynamic source) => emit('apiSourceUpdated', [source]);
  void themeUpdated(dynamic theme) => emit('themeUpdated', [theme]);
  void bgPicUpdated(String? bgPic) => emit('bgPicUpdated', [bgPic]);
  void playerMusicInfoChanged(dynamic musicInfo) => emit('playerMusicInfoChanged', [musicInfo]);
  void playMusicInfoChanged(dynamic playMusicInfo) => emit('playMusicInfoChanged', [playMusicInfo]);
  void playInfoChanged(dynamic playInfo) => emit('playInfoChanged', [playInfo]);
  void playStateTextChanged(String text) => emit('playStateTextChanged', [text]);
  void playStateChanged(bool state) => emit('playStateChanged', [state]);
  void playProgressChanged(dynamic progress) => emit('playProgressChanged', [progress]);
  void playPlayedListChanged(dynamic playedList) => emit('playPlayedListChanged', [playedList]);
  void playTempPlayListChanged(dynamic tempPlayList) => emit('playTempPlayListChanged', [tempPlayList]);
  void mylistUpdated(List<Map<String, dynamic>> lists) => emit('mylistUpdated', [lists]);
  void mylistToggled(dynamic id) => emit('mylistToggled', [id]);
  void fetchingListStatusUpdated(Map<String, bool> status) => emit('fetchingListStatusUpdated', [status]);
  void syncStatusUpdated(dynamic status) => emit('syncStatusUpdated', [status]);
  void versionInfoUpdated(dynamic info) => emit('versionInfoUpdated', [info]);
  void versionInfoIgnoreVersionUpdated(String? version) => emit('versionInfoIgnoreVersionUpdated', [version]);
  void versionDownloadProgressUpdated(dynamic progress) => emit('versionDownloadProgressUpdated', [progress]);
  void componentIdsUpdated(dynamic ids) => emit('componentIdsUpdated', [ids]);
  void navActiveIdUpdated(String id) => emit('navActiveIdUpdated', [id]);
}

final stateEvent = StateEvent();
