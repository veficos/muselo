import 'dart:async';

import '../../config/global_data.dart';
import '../../plugins/player/service.dart' show registerPlaybackService;
import '../../store/common/action.dart' as common_actions;
import '../../utils/boot_log.dart';
import '../../utils/log.dart';
import '../../utils/tools.dart';
import '../api_source.dart';
import '../cloud/relay.dart' show startCloudRelayForMediaServers;
import '../common.dart';
import '../version.dart';
import 'common.dart';
import 'data_init.dart';
import 'deeplink/index.dart';
import 'i18n.dart';
import 'player/index.dart';
import 'sync.dart';
import 'theme.dart';
import '../../navigation/navigation.dart' show currentStackId, popToHomeScreen, pushMusicRepoGuideScreen;
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../local_folder_lists.dart' show scheduleLocalFolderAutoSync;
import '../music_repo.dart' show initMusicRepos, scheduleMusicRepoAutoUpdate, shouldShowMusicRepoGuide;
import 'user_api/index.dart';
import '../platform_availability.dart';
import '../../store/common/state.dart' show commonState;

bool _isFirstPush = true;
Future<void> _handlePushedHomeScreen() async {
  await cheatTip();
  if (_isFirstPush) {
    _isFirstPush = false;
    // 首次启动且还没有任何音乐源：先走音乐仓库引导，关闭后再检查更新。
    if (await shouldShowMusicRepoGuide()) await pushMusicRepoGuideScreen(currentStackId);
    checkUpdate();
    initDeeplink();
  }
}

bool _isInited = false;

/// 返回 handlePushedHomeScreen（首页显示后调用）
Future<Future<void> Function()> init() async {
  if (_isInited) return _handlePushedHomeScreen;
  bootLog('Initing...');
  common_actions.setFontSize(muselo.fontSize);
  bootLog('Font size changed.');
  bindAppEventNav();
  final setting = await initSetting();
  bootLog('Setting inited.');
  // 日志开关：关闭时丢弃启动早期缓冲的日志；同步与音乐源日志跟随总开关
  final logEnabled = setting['common.isEnableLog'] == true;
  setLogEnabled(logEnabled);
  muselo.isEnableSyncLog = logEnabled;
  muselo.isEnableUserApiLog = logEnabled;

  await initTheme(setting);
  bootLog('Theme inited.');
  await initI18n(setting);
  bootLog('I18n inited.');

  await initUserApi(setting);
  initPlatformAvailability();
  platformSourceInstalled.addListener(() {
    if (platformSourceInstalled.value) return;
    // 最后一个平台源被删除：离开首页/排行榜/搜索；PC 上设置在浮窗里，顺带关掉主窗口里叠着的歌单详情等页面。
    if (isDesktopPlatform) unawaited(popToHomeScreen());
    if (!navAvailable(commonState.navActiveId)) setNavActiveId(fallbackNavId);
  });
  await initMusicRepos();
  bootLog('User Api inited.');

  initApiSources(setting);
  bootLog('Api inited.');

  registerPlaybackService();
  bootLog('Playback Service Registered.');
  await initPlayer(setting);
  bootLog('Player inited.');
  await dataInit(setting);
  bootLog('Data inited.');
  await initCommonState(setting);
  bootLog('Common State inited.');

  initSync(setting);
  bootLog('Sync inited.');

  _isInited = true;
  scheduleMusicRepoAutoUpdate();
  scheduleLocalFolderAutoSync();
  unawaited(startCloudRelayForMediaServers().catchError((Object e) => log.warn('[网盘] 中转启动失败：$e')));
  return _handlePushedHomeScreen;
}
