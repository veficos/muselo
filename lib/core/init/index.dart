import 'dart:async';

import '../../config/global_data.dart';
import '../../plugins/player/service.dart' show registerPlaybackService;
import '../../plugins/player/track_player.dart' show trackPlayer;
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
import '../../navigation/navigation.dart' show currentStackId, popToHomeScreen, pushSourceRepoGuideScreen;
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../local_folder_lists.dart' show scheduleLocalFolderAutoSync;
import '../equalizer/index.dart' show initEqualizer;
import '../source_repo.dart' show initSourceRepos, scheduleSourceRepoAutoUpdate, shouldShowSourceRepoGuide;
import 'user_api/index.dart';
import '../plugin_scripts.dart' show startPluginScriptWatch;
import '../../utils/plugin_folders.dart' show initPluginFolders;
import '../platform_availability.dart' show initPlatformAvailability, platformSourceInstalled;

bool _isFirstPush = true;

/// 首页显示后调用：每次都检查防骗提示，首次还会走源仓库引导、检查更新并开始处理深链接。
Future<void> _handlePushedHomeScreen() async {
  await cheatTip();
  if (_isFirstPush) {
    _isFirstPush = false;
    // 首次启动且还没有任何音乐源时先走源仓库引导，引导关闭后再检查更新
    if (await shouldShowSourceRepoGuide()) await pushSourceRepoGuideScreen(currentStackId);
    checkUpdate();
    initDeeplink();
  }
}

bool _isInited = false;

/// 应用启动初始化，按依赖顺序初始化设置、主题、语言、音源、播放器、数据和同步等。
///
/// 只执行一次；返回一个回调，调用方须在首页显示后调用它。
Future<Future<void> Function()> init() async {
  if (_isInited) return _handlePushedHomeScreen;
  bootLog('Initing...');
  common_actions.setFontSize(muselo.fontSize);
  bootLog('Font size changed.');
  bindAppEventNav();
  final setting = await initSetting();
  bootLog('Setting inited.');
  // 歌曲缓存位置（设置 › 存储空间）必须在播放器初始化前设好，缓存统计与清理都依赖它
  trackPlayer.setCacheRoot(setting['player.cacheDir']?.toString());
  // 日志开关：关闭时丢弃启动早期缓冲的日志；同步日志与音乐源日志跟随总开关
  final logEnabled = setting['common.isEnableLog'] == true;
  setLogEnabled(logEnabled);
  muselo.isEnableSyncLog = logEnabled;
  muselo.isEnableUserApiLog = logEnabled;
  // 主题、音乐源、均衡器等脚本都从脚本文件夹（plugins/）读取，必须先确定它的位置
  try {
    await initPluginFolders();
  } catch (e) {
    log.warn('plugins folder init failed: $e');
  }

  await initTheme(setting);
  bootLog('Theme inited.');
  await initI18n(setting);
  bootLog('I18n inited.');

  await initUserApi(setting);
  initPlatformAvailability();
  platformSourceInstalled.addListener(() {
    if (platformSourceInstalled.value) return;
    // 最后一个平台源被删除后，导航标签保留、也不强制切到收藏页，歌单/排行榜/搜索原地显示空状态。
    // PC 的设置在浮窗里打开，主窗口可能还叠着来自平台源的歌单详情等页面，它们已失效，一并关掉
    if (isDesktopPlatform) unawaited(popToHomeScreen());
  });
  await initSourceRepos();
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
  scheduleSourceRepoAutoUpdate();
  // 均衡器套用上次的设置（播放器重建时由 trackPlayer 自动重新写入）；完成后扫描一次脚本文件夹并开始监视，
  // 用户放入、删除或修改脚本即时生效
  unawaited(initEqualizer().whenComplete(startPluginScriptWatch));
  scheduleLocalFolderAutoSync();
  unawaited(startCloudRelayForMediaServers().catchError((Object e) => log.warn('[网盘] 中转启动失败：$e')));
  return _handlePushedHomeScreen;
}
