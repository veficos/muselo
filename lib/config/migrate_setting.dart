import '../utils/index.dart';
import '../utils/legacy_setting_object.dart';
import '../utils/legacy_string.dart' show legacyJsonEqual;
import '../utils/legacy_undefined.dart';
import 'legacy_values.dart';

Map<String, dynamic> migrateOldSetting(dynamic input) {
  final setting = LegacySettingObject(input).spread();
  dynamic g(String a, [String? b, String? c, String? d]) {
    dynamic v = legacyProperty(setting, a);
    for (final k in [b, c, d]) {
      if (k == null) break;
      v = legacyNullish(v) ? legacyUndefined : legacyProperty(v, k);
    }
    return v;
  }

  if (compareVer(g('version'), '2.0') < 0) {
    setting['player.startupAutoPlay'] = g('startupAutoPlay');
    setting['player.togglePlayMethod'] = g('player', 'togglePlayMethod');
    setting['player.isSavePlayTime'] = g('player', 'isSavePlayTime');
    setting['player.cacheSize'] = g('player', 'cacheSize');
    setting['player.timeoutExit'] = g('player', 'timeoutExit');
    setting['player.timeoutExitPlayed'] = g('player', 'timeoutExitPlayed');
    setting['player.isHandleAudioFocus'] = g('player', 'isHandleAudioFocus');
    setting['player.isShowLyricTranslation'] = g(
      'player',
      'isShowLyricTranslation',
    );
    setting['player.isShowLyricRoma'] = g('player', 'isShowLyricRoma');
    setting['player.isShowNotificationImage'] = g(
      'player',
      'isShowNotificationImage',
    );
    setting['player.isS2t'] = g('player', 'isS2t');
    setting['playDetail.portrait.style.lrcFontSize'] = g(
      'player',
      'portrait',
      'style',
      'lrcFontSize',
    );
    setting['playDetail.landscape.style.lrcFontSize'] = g(
      'player',
      'landscape',
      'style',
      'lrcFontSize',
    );
    setting['desktopLyric.enable'] = g('desktopLyric', 'enable');
    setting['desktopLyric.isLock'] = g('desktopLyric', 'isLock');
    setting['desktopLyric.width'] = g('desktopLyric', 'width');
    setting['desktopLyric.maxLineNum'] = g('desktopLyric', 'maxLineNum');
    setting['desktopLyric.isSingleLine'] = g('desktopLyric', 'isSingleLine');
    setting['desktopLyric.showToggleAnima'] = g(
      'desktopLyric',
      'showToggleAnima',
    );
    setting['desktopLyric.position.x'] = g('desktopLyric', 'position', 'x');
    setting['desktopLyric.position.y'] = g('desktopLyric', 'position', 'y');
    setting['desktopLyric.textPosition.x'] = g(
      'desktopLyric',
      'textPosition',
      'x',
    );
    setting['desktopLyric.textPosition.y'] = g(
      'desktopLyric',
      'textPosition',
      'y',
    );
    setting['desktopLyric.style.fontSize'] = g(
      'desktopLyric',
      'style',
      'fontSize',
    );
    setting['desktopLyric.style.opacity'] = g(
      'desktopLyric',
      'style',
      'opacity',
    );
    setting['list.isClickPlayList'] = g('list', 'isClickPlayList');
    setting['list.isShowSource'] = g('list', 'isShowSource');
    setting['list.isSaveScrollLocation'] = g('list', 'isSaveScrollLocation');
    setting['list.addMusicLocationType'] = g('list', 'addMusicLocationType');
    setting['common.themeId'] = g('themeId');
    setting['common.isAutoTheme'] = g('isAutoTheme');
    setting['common.langId'] = g('langId');
    setting['common.apiSource'] = g('apiSource');
    setting['common.sourceNameType'] = g('sourceNameType');
    setting['common.shareType'] = g('shareType');
    setting['common.isAgreePact'] = g('isAgreePact');
    setting['sync.enable'] = g('sync', 'enable');
    setting['theme.id'] = g('themeId');
  }
  return setting;
}

Map<String, dynamic> migrateSetting(dynamic input) {
  final setting = LegacySettingObject(input).spread();

  if (legacyJsonEqual(legacyProperty(setting, 'version'), '2.0')) {
    setting['version'] = '2.1';
  }
  if (legacyJsonEqual(legacyProperty(setting, 'version'), '2.1')) {
    if (legacyTruthy(legacyProperty(setting, 'player.isEnableAudioOffload'))) {
      setting['player.isEnableAudioOffload'] = false;
    }
  }
  if (legacyProperty(setting, 'theme.museloBrand') != true) {
    if (legacyJsonEqual(legacyProperty(setting, 'theme.id'), 'green')) setting['theme.id'] = 'muselo';
    if (legacyJsonEqual(legacyProperty(setting, 'theme.lightId'), 'green')) setting['theme.lightId'] = 'muselo';
    if (legacyJsonEqual(legacyProperty(setting, 'theme.darkId'), 'black')) setting['theme.darkId'] = 'muselo_dark';
    setting['theme.museloBrand'] = true;
  }
  if (legacyProperty(setting, 'theme.whiteDefault') != true) {
    if (legacyJsonEqual(legacyProperty(setting, 'theme.id'), 'muselo')) setting['theme.id'] = 'muselo_white';
    if (legacyJsonEqual(legacyProperty(setting, 'theme.lightId'), 'muselo')) setting['theme.lightId'] = 'muselo_white';
    setting['theme.whiteDefault'] = true;
  }
  // 「左右滑动切换标签页」的默认值由开改为关（iOS 标签栏不支持横滑切换）。旧版没有记录用户是否动过它，
  // 开着的一律按旧默认值处理，迁移一次改成关；之后用户再打开就保留。
  if (legacyProperty(setting, 'common.homePageScrollOffDefault') != true) {
    if (legacyProperty(setting, 'common.homePageScroll') == true) setting['common.homePageScroll'] = false;
    setting['common.homePageScrollOffDefault'] = true;
  }
  // 均衡器、「拖动歌词调整播放进度」的默认值由关改为开。旧版没有记录用户是否动过它们，关着的一律按旧默认值处理，
  // 迁移一次改成开；之后用户再关掉就保留。
  if (legacyProperty(setting, 'common.eqLyricSeekOnDefault') != true) {
    if (legacyProperty(setting, 'player.equalizer.enable') == false) setting['player.equalizer.enable'] = true;
    if (legacyProperty(setting, 'playDetail.isShowLyricProgressSetting') == false) setting['playDetail.isShowLyricProgressSetting'] = true;
    setting['common.eqLyricSeekOnDefault'] = true;
  }
  return setting;
}
