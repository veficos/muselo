import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:tray_manager/tray_manager.dart';

import '../core/player/player.dart' show playNext, playPrev, togglePlay;
import '../config/legacy_values.dart' show legacyTruthy;
import '../lang/i18n.dart';
import '../store/player/state.dart';
import '../utils/platform_features.dart';
import 'window.dart';

/// PC 托盘图标（Windows 通知区域、Linux StatusNotifier / AppIndicator）：最小化或「关闭时最小化」时
/// 窗口藏起来并从任务栏消失，只留托盘图标；单击图标（Linux 为菜单里的「显示 Muselo」）恢复窗口，
/// 右键菜单可播放 / 暂停、切歌、退出。
///
/// macOS 不用托盘：最小化留在程序坞，关闭窗口时隐藏、点程序坞图标再打开（见 [DesktopWindow]）。
/// Linux 桌面没有托盘宿主（如 GNOME 未装 AppIndicator 扩展）时不启用，最小化仍到任务栏，免得窗口找不回来。
class DesktopTray with TrayListener {
  DesktopTray._();
  static final DesktopTray instance = DesktopTray._();

  bool _ready = false;
  Future<void>? _initializing;

  /// 托盘图标已显示：最小化时可以藏到托盘。
  bool get available => _ready;

  Future<void> init() => _initializing ??= _init();

  Future<void> _init() async {
    if (!isWindowsPlatform && !isLinuxPlatform) return;
    try {
      if (isLinuxPlatform && !await _linuxHasTrayHost()) {
        debugPrint('tray: no StatusNotifier host, minimize stays in the taskbar');
        return;
      }
      await trayManager.setIcon(trayIconPath(isWindowsPlatform, Platform.environment['MUSELO_RUNTIME_DIR']));
      if (!isLinuxPlatform) await trayManager.setToolTip('Muselo');
      await refreshMenu();
      trayManager.addListener(this);
      _ready = true;
    } catch (err) {
      debugPrint('tray init failed: $err');
    }
  }

  /// 会话总线上有 StatusNotifierWatcher（KDE、Cinnamon、带 AppIndicator 扩展的 GNOME 等）才算有托盘。
  static Future<bool> _linuxHasTrayHost() async {
    for (final watcher in const ['org.kde.StatusNotifierWatcher', 'org.freedesktop.StatusNotifierWatcher']) {
      try {
        final r = await Process.run('dbus-send', [
          '--session',
          '--print-reply',
          '--dest=org.freedesktop.DBus',
          '/org/freedesktop/DBus',
          'org.freedesktop.DBus.NameHasOwner',
          'string:$watcher',
        ]).timeout(const Duration(seconds: 2));
        if (r.exitCode == 0 && '${r.stdout}'.contains('boolean true')) return true;
      } catch (_) {
        // 没有 dbus-send 时再试 gdbus
        try {
          final r = await Process.run('gdbus', [
            'call',
            '--session',
            '--dest',
            'org.freedesktop.DBus',
            '--object-path',
            '/org/freedesktop/DBus',
            '--method',
            'org.freedesktop.DBus.NameHasOwner',
            watcher,
          ]).timeout(const Duration(seconds: 2));
          if (r.exitCode == 0 && '${r.stdout}'.contains('true')) return true;
        } catch (_) {}
      }
    }
    return false;
  }

  /// 托盘菜单（语言切换、播放状态变化后在下次弹出前重建）。
  Future<void> refreshMenu() async {
    final playing = playerState.isPlay;
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'show', label: i18n.t('desktop_tray_show')),
      MenuItem.separator(),
      MenuItem(key: 'toggle', label: i18n.t(playing ? 'desktop_tray_pause' : 'desktop_tray_play')),
      MenuItem(key: 'prev', label: i18n.t('desktop_tray_prev')),
      MenuItem(key: 'next', label: i18n.t('desktop_tray_next')),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: i18n.t('desktop_tray_quit')),
    ]));
  }

  bool get _hasMusic => legacyTruthy(playerState.musicInfo['id']);

  @override
  void onTrayIconMouseDown() => unawaited(DesktopWindow.instance.showFromTray());

  @override
  void onTrayIconRightMouseDown() {
    unawaited(refreshMenu().then((_) => trayManager.popUpContextMenu()));
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        unawaited(DesktopWindow.instance.showFromTray());
      case 'toggle':
        if (_hasMusic) togglePlay();
        // Linux 的菜单常驻，点完后按新的播放状态更新文字
        Timer(const Duration(milliseconds: 400), () => unawaited(refreshMenu()));
      case 'prev':
        if (_hasMusic) unawaited(playPrev());
      case 'next':
        if (_hasMusic) unawaited(playNext());
      case 'quit':
        unawaited(DesktopWindow.instance.quit());
    }
  }

  /// 退出前移除托盘图标（Windows 不移除会在通知区域残留到鼠标划过）。
  Future<void> destroy() async {
    if (!_ready) return;
    _ready = false;
    trayManager.removeListener(this);
    try {
      await trayManager.destroy();
    } catch (_) {}
  }
}

/// 托盘图标路径。tray_manager 按 exe 所在目录拼 data/flutter_assets/<路径>；Windows 单文件版的
/// data 解在别处（[runtimeDir]，见 windows/runner/single_file.cpp），这时给绝对路径（拼接时会覆盖前面的部分）。
@visibleForTesting
String trayIconPath(bool windows, String? runtimeDir) {
  final asset = windows ? 'assets/desktop/tray/tray_icon.ico' : 'assets/desktop/tray/tray_icon.png';
  if (runtimeDir == null || runtimeDir.isEmpty) return asset;
  final sep = windows ? r'\' : '/';
  return [runtimeDir, 'data', 'flutter_assets', ...asset.split('/')].join(sep);
}

