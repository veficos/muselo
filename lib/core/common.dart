import 'platform_availability.dart' show fallbackNavId, navAvailable;
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/scheduler.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config/constant.dart';
import '../config/setting.dart' as config_setting;
import '../desktop/window.dart' show DesktopWindow;
import '../event/app_event.dart';
import '../event/state_event.dart';
import '../lang/i18n.dart' as lang;
import '../plugins/player/utils.dart' as player_utils;
import '../plugins/storage.dart';
import '../store/common/action.dart' as common_actions;
import '../store/common/state.dart';
import '../store/setting/action.dart' as setting_actions;
import '../store/setting/state.dart';
import '../utils/common.dart';
import '../utils/data.dart';
import '../utils/native_modules/lyric_desktop.dart' as lyric_desktop;
import '../utils/native_modules/utils.dart' as native_utils;
import '../utils/platform_features.dart' show isDesktopPlatform;
import 'desktop_lyric.dart' as desktop_lyric;
import 'local_music.dart' show LocalMusicLibrary;
import '../utils/frame.dart';

final _throttleSaveSetting = throttle((_) {
  saveData(StorageDataPrefix.setting, settingState.setting);
});

/// 初始化设置
Future<Map<String, dynamic>> initSetting() async {
  final setting = (await config_setting.initSetting()).setting;
  setting_actions.updateSetting(setting);
  return setting;
}

/// 更新设置
void updateSetting(Map<String, dynamic> setting) {
  setting_actions.updateSetting(setting);
  _throttleSaveSetting();
}

void setLanguage(String locale) {
  updateSetting({'common.langId': locale});
  stateEvent.languageChanged(locale);
  requestAnimationFrame(() => lang.setLanguage(locale));
  SchedulerBinding.instance.scheduleFrame();
}

bool _isDestroying = false;
void exitApp(String reason) {
  // ignore: avoid_print
  print('Handle Exit App, Reason: $reason');
  // PC（定时退出等）：与点关闭按钮退出走同一条路径——先存窗口位置、释放原生资源，再关窗口。
  if (isDesktopPlatform) {
    unawaited(DesktopWindow.instance.quit());
    return;
  }
  if (_isDestroying) return;
  _isDestroying = true;
  Future.wait<dynamic>([
    Future.sync(() => desktop_lyric.hideDesktopLyric()),
    Future.sync(() => player_utils.destroy()),
    Future.sync(() => lyric_desktop.hideDesktopLyricView()),
  ], eagerError: true).whenComplete(() {
    _isDestroying = false;
    native_utils.exitApp();
  });
}

/// PC 退出前释放原生资源，必须在窗口销毁（引擎关闭）之前完成：
/// - 播放器：mpv 的事件 isolate 阻塞在原生调用里、音频线程还在跑，引擎带着它们关掉会在退出时崩溃；
/// - 桌面歌词窗：先隐藏，停掉逐帧刷新与原生悬停轮询，免得往已关闭的引擎发消息；
/// - 本地音乐文件夹监视与待执行的重新扫描；
/// - 设置：写入有 1 秒节流，刚改完就退出时立即落盘。
/// 每一步出错都不影响其他步骤。
Future<void> releaseDesktopResources() async {
  Future<void> quietly(FutureOr<void> Function() task) async {
    try {
      await task();
    } catch (err) {
      // ignore: avoid_print
      print('release on exit failed: $err');
    }
  }

  await Future.wait<void>([
    quietly(() => lyric_desktop.hideDesktopLyricView()),
    quietly(player_utils.destroy),
    quietly(LocalMusicLibrary.instance.stopWatching),
    quietly(() => saveData(StorageDataPrefix.setting, settingState.setting)),
  ]);
}

void setFontSize(double size) {
  common_actions.setFontSize(size);
  saveFontSize(size);
}

void setStatusbarHeight(double size) {
  common_actions.setStatusbarHeight(size);
}

/// name: ComponentIds.xxx
void setComponentId(String name, String id) {
  common_actions.setComponentId(name, id);
}

void removeComponentId(String id) {
  common_actions.removeComponentId(id);
}

/// 没有平台源时首页歌单、排行榜与搜索不可用，改去收藏页（不记成上次的页面，装上平台源后下次启动仍回原页）。
void setNavActiveId(String id) {
  final redirected = !navAvailable(id);
  if (redirected) id = fallbackNavId;
  if (id == commonState.navActiveId) return;
  common_actions.setNavActiveId(id);
  if (id != 'nav_setting' && !redirected) {
    common_actions.setLastNavActiveId(id);
    saveViewPrevState({'id': id});
  }
}

/// Android 11+（API 30）起 targetSdk ≥ 30 的应用不再享有 requestLegacyExternalStorage，
/// READ/WRITE_EXTERNAL_STORAGE 无法读写共享存储里的任意路径，只能靠「所有文件访问权限」。
bool get _needsAllFilesAccess => native_utils.androidSdkInt >= 30;

/// 已有「所有文件访问权限」，或 Android 11 以下已有存储权限时视为已授权。
/// iOS 没有存储权限：应用总能读写自己的沙盒（「文件」› 我的 iPhone › Muselo），沙盒外的文件只能经系统文件选择器授权，
/// 所以直接视为已授权，不调用 permission_handler，也不弹 Android 式的权限说明。
Future<bool> checkStoragePermissions() async {
  if (Platform.isIOS) return true;
  if (await Permission.manageExternalStorage.isGranted) return true;
  if (_needsAllFilesAccess) return false;
  return Permission.storage.isGranted;
}

/// 请求存储权限：true 已授权；false 拒绝；null 永久拒绝（不再询问）
Future<bool?> requestStoragePermission() async {
  if (await checkStoragePermissions()) return true;
  try {
    final status = await (_needsAllFilesAccess ? Permission.manageExternalStorage : Permission.storage).request();
    if (status.isGranted) return true;
    return status.isPermanentlyDenied ? null : false;
  } catch (_) {
    return false;
  }
}

void setBgPic(String? pic) {
  common_actions.setBgPic(pic);
}

/// 注入 appEvent.jumpListPosition 所需的导航函数
void bindAppEventNav() {
  appEvent.getNavActiveId = () => commonState.navActiveId;
  appEvent.setNavActiveIdFn = setNavActiveId;
}
