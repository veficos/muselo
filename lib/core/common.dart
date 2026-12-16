import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/scheduler.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config/constant.dart';
import '../config/setting.dart' as config_setting;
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
import 'desktop_lyric.dart' as desktop_lyric;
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

void setNavActiveId(String id) {
  if (id == commonState.navActiveId) return;
  common_actions.setNavActiveId(id);
  if (id != 'nav_setting') {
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
