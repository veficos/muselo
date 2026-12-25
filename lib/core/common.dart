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

// 设置写盘节流，避免连续修改时频繁落盘（退出前由 [releaseDesktopResources] 补写）
final _throttleSaveSetting = throttle((_) {
  saveData(StorageDataPrefix.setting, settingState.setting);
});

/// 读取持久化的设置并写入设置 store，返回完整设置。
Future<Map<String, dynamic>> initSetting() async {
  final setting = (await config_setting.initSetting()).setting;
  setting_actions.updateSetting(setting);
  return setting;
}

/// 合并更新设置 store 并节流保存到存储。
void updateSetting(Map<String, dynamic> setting) {
  setting_actions.updateSetting(setting);
  _throttleSaveSetting();
}

/// 切换界面语言：保存设置、广播事件，并在下一帧切换翻译。
void setLanguage(String locale) {
  updateSetting({'common.langId': locale});
  stateEvent.languageChanged(locale);
  requestAnimationFrame(() => lang.setLanguage(locale));
  SchedulerBinding.instance.scheduleFrame();
}

bool _isDestroying = false;

/// 退出应用。[reason] 只用于日志。移动端先释放播放器和桌面歌词再结束进程，重复调用会被忽略。
void exitApp(String reason) {
  // ignore: avoid_print
  print('Handle Exit App, Reason: $reason');
  // PC 上（如定时退出）与点关闭按钮走同一条路径：先保存窗口位置、释放原生资源，再关闭窗口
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

/// PC 退出前释放原生资源，必须在窗口销毁（引擎关闭）之前完成。各步并行执行，单步出错不影响其它步骤：
/// - 播放器：mpv 的事件 isolate 阻塞在原生调用里、音频线程仍在运行，带着它们关闭引擎会在退出时崩溃；
/// - 桌面歌词窗：先隐藏，停止逐帧刷新和原生悬停轮询，避免向已关闭的引擎发消息；
/// - 本地音乐：停止文件夹监视和待执行的重新扫描；
/// - 设置：平时写入有节流，刚改完就退出时在这里立即落盘。
///
/// [player] 为 false 时跳过播放器（Windows 随后直接结束进程，声音随进程一起停止）。
Future<void> releaseDesktopResources({bool player = true}) async {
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
    if (player) quietly(player_utils.destroy),
    quietly(LocalMusicLibrary.instance.stopWatching),
    quietly(() => saveData(StorageDataPrefix.setting, settingState.setting)),
  ]);
}

/// 设置字体缩放并持久化。
void setFontSize(double size) {
  common_actions.setFontSize(size);
  saveFontSize(size);
}

void setStatusbarHeight(double size) {
  common_actions.setStatusbarHeight(size);
}

/// 登记组件 id，[name] 取 `ComponentIds` 中的常量。
void setComponentId(String name, String id) {
  common_actions.setComponentId(name, id);
}

void removeComponentId(String id) {
  common_actions.removeComponentId(id);
}

/// 切换底部/侧边导航。设置页以外的导航会记为「上次导航」并持久化，以便下次启动恢复。
///
/// 没有平台源时也照常切到歌单、排行榜、搜索页，由页面显示空状态，不再自动改去收藏页。
void setNavActiveId(String id) {
  if (id == commonState.navActiveId) return;
  common_actions.setNavActiveId(id);
  if (id != 'nav_setting') {
    common_actions.setLastNavActiveId(id);
    saveViewPrevState({'id': id});
  }
}

// Android 11（API 30）起，targetSdk ≥ 30 的应用不再享有 requestLegacyExternalStorage，
// READ/WRITE_EXTERNAL_STORAGE 无法读写共享存储中的任意路径，只能申请「所有文件访问权限」。
bool get _needsAllFilesAccess => native_utils.androidSdkInt >= 30;

/// 是否已有存储权限：已获「所有文件访问权限」，或 Android 11 以下已有普通存储权限。
///
/// iOS 没有存储权限概念：应用总能读写自己的沙盒（「文件」› 我的 iPhone › Muselo），沙盒外文件只能经系统
/// 文件选择器授权，所以直接返回 true，不调用 permission_handler，也不弹 Android 式的权限说明。
Future<bool> checkStoragePermissions() async {
  if (Platform.isIOS) return true;
  if (await Permission.manageExternalStorage.isGranted) return true;
  if (_needsAllFilesAccess) return false;
  return Permission.storage.isGranted;
}

/// 请求存储权限。返回 true 已授权，false 被拒绝，null 被永久拒绝（系统不再弹窗，需去设置里开启）。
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

/// 把导航读写函数注入 [appEvent]，供跳转列表位置等功能切换导航。
void bindAppEventNav() {
  appEvent.getNavActiveId = () => commonState.navActiveId;
  appEvent.setNavActiveIdFn = setNavActiveId;
}
