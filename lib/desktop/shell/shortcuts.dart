import '../../core/platform_availability.dart' show visibleNavMenus;
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../components/common/modal_host.dart' show MuseloModalHostState;
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../core/common.dart' show setNavActiveId;
import '../../core/player/player.dart';
import '../../lang/i18n.dart';
import '../../store/player/state.dart';
import '../window.dart';
import 'controls.dart';
import 'desktop_navigation.dart';
import 'settings_window.dart' show openDesktopSettings;
import 'player_bar.dart' show changeDesktopVolume, openDesktopNowPlaying, toggleDesktopFloatingLyric;
import 'queue_panel.dart' show desktopQueueVisible, toggleDesktopQueue;

bool get _hasMusic => legacyTruthy(playerState.musicInfo['id']);

/// 第 [i] 个侧边栏页面（⌘1…3 / Ctrl+1…3）。设置不占数字键，用 ⌘, / Ctrl+,。
void _openNav(int i) {
  final pages = visibleNavMenus.where((m) => m.id != 'nav_setting').toList();
  if (i < pages.length) setNavActiveId(pages[i].id);
}

/// 桌面全局快捷键。
///
/// Windows / Linux 在这里处理全部快捷键；macOS 的带修饰键的快捷键都挂在菜单栏上（HIG：每个命令
/// 都应能从菜单栏找到），由系统菜单分发，这里只处理没有修饰键的空格、Esc 与媒体键，避免重复触发。
/// 焦点在文本框里时不拦截（空格、方向键都属于输入），有弹窗时让位给弹窗。
class DesktopShortcuts {
  final FocusNode shellFocus;
  final VoidCallback toggleSidebar;
  DesktopShortcuts({required this.shellFocus, required this.toggleSidebar});

  static bool get _typing {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    return context.widget is EditableText || context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// 焦点不在某个按钮、滑条等控件上（空格不会被控件当作「按下」）。
  bool get _focusIdle {
    final f = FocusManager.instance.primaryFocus;
    return f == null || f is FocusScopeNode || identical(f, shellFocus);
  }

  bool handle(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    final key = event.logicalKey;
    final repeat = event is KeyRepeatEvent;

    // 媒体键：任何时候都响应。
    if (key == LogicalKeyboardKey.mediaPlayPause || key == LogicalKeyboardKey.mediaPlay || key == LogicalKeyboardKey.mediaPause) {
      if (!repeat && _hasMusic) togglePlay();
      return true;
    }
    if (key == LogicalKeyboardKey.mediaTrackNext) {
      if (!repeat && _hasMusic) unawaited(playNext());
      return true;
    }
    if (key == LogicalKeyboardKey.mediaTrackPrevious) {
      if (!repeat && _hasMusic) unawaited(playPrev());
      return true;
    }
    if (MuseloModalHostState.hasVisibleWindow || _typing) return false;

    final keyboard = HardwareKeyboard.instance;
    final primary = primaryModifierPressed;
    final shift = keyboard.isShiftPressed;
    final alt = keyboard.isAltPressed;
    final noModifiers = !primary && !shift && !alt && !keyboard.isMetaPressed && !keyboard.isControlPressed;

    if (noModifiers && key == LogicalKeyboardKey.space && _focusIdle) {
      if (!repeat && _hasMusic) togglePlay();
      return _hasMusic;
    }
    if (noModifiers && key == LogicalKeyboardKey.escape) {
      // 播放队列抽屉开着时，Esc 先关掉它。
      if (desktopQueueVisible.value) {
        if (!repeat) desktopQueueVisible.value = false;
        return true;
      }
      if (repeat || !DesktopNavigation.instance.canGoBack) return false;
      unawaitedBack();
      return true;
    }
    if (isMacDesktop) return false;

    // —— Windows / Linux ——
    if (noModifiers && key == LogicalKeyboardKey.f11) {
      if (!repeat) unawaited(DesktopWindow.instance.toggleFullScreen());
      return true;
    }
    if (alt && !primary && !shift && key == LogicalKeyboardKey.arrowLeft) {
      if (!repeat) unawaitedBack();
      return true;
    }
    if (primary && alt && !shift && key == LogicalKeyboardKey.keyS) {
      if (!repeat) toggleSidebar();
      return true;
    }
    if (primary && shift && !alt && key == LogicalKeyboardKey.keyP) {
      if (!repeat) toggleDesktopQueue();
      return true;
    }
    if (primary && shift && !alt && key == LogicalKeyboardKey.keyL) {
      if (!repeat) unawaited(toggleDesktopFloatingLyric());
      return true;
    }
    if (!primary || alt || shift) return false;
    switch (key) {
      case LogicalKeyboardKey.arrowRight:
        if (!repeat && _hasMusic) unawaited(playNext());
        return true;
      case LogicalKeyboardKey.arrowLeft:
        if (!repeat && _hasMusic) unawaited(playPrev());
        return true;
      case LogicalKeyboardKey.arrowUp:
        changeDesktopVolume(0.05);
        return true;
      case LogicalKeyboardKey.arrowDown:
        changeDesktopVolume(-0.05);
        return true;
    }
    if (repeat) return false;
    switch (key) {
      case LogicalKeyboardKey.keyF:
        openDesktopSearch();
        return true;
      case LogicalKeyboardKey.keyL:
        openDesktopNowPlaying();
        return true;
      case LogicalKeyboardKey.comma:
        openDesktopSettings();
        return true;
      case LogicalKeyboardKey.digit1:
        _openNav(0);
        return true;
      case LogicalKeyboardKey.digit2:
        _openNav(1);
        return true;
      case LogicalKeyboardKey.digit3:
        _openNav(2);
        return true;
    }
    return false;
  }
}

/// macOS 菜单栏：应用菜单、播放控制、显示、窗口。快捷键都在这里登记，系统负责分发与显示。
List<PlatformMenuItem> buildMacMenus(BuildContext context, {required bool sidebarCollapsed, required VoidCallback toggleSidebar}) {
  final t = context.t;
  final pages = visibleNavMenus.where((m) => m.id != 'nav_setting').toList();
  return [
    PlatformMenu(label: 'Muselo', menus: [
      if (PlatformProvidedMenuItem.hasMenu(PlatformProvidedMenuItemType.about))
        const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.about),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t('desktop_menu_settings'),
          shortcut: const SingleActivator(LogicalKeyboardKey.comma, meta: true),
          onSelected: openDesktopSettings,
        ),
      ]),
      const PlatformMenuItemGroup(members: [
        PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.servicesSubmenu),
      ]),
      const PlatformMenuItemGroup(members: [
        PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
        PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hideOtherApplications),
        PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.showAllApplications),
      ]),
      const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
    ]),
    PlatformMenu(label: t('desktop_menu_controls'), menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(label: t('desktop_menu_play_pause'), onSelected: () => _hasMusic ? togglePlay() : null),
        PlatformMenuItem(
          label: t('play_next'),
          shortcut: const SingleActivator(LogicalKeyboardKey.arrowRight, meta: true),
          onSelected: () => _hasMusic ? unawaited(playNext()) : null,
        ),
        PlatformMenuItem(
          label: t('play_prev'),
          shortcut: const SingleActivator(LogicalKeyboardKey.arrowLeft, meta: true),
          onSelected: () => _hasMusic ? unawaited(playPrev()) : null,
        ),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t('desktop_menu_volume_up'),
          shortcut: const SingleActivator(LogicalKeyboardKey.arrowUp, meta: true),
          onSelected: () => changeDesktopVolume(0.05),
        ),
        PlatformMenuItem(
          label: t('desktop_menu_volume_down'),
          shortcut: const SingleActivator(LogicalKeyboardKey.arrowDown, meta: true),
          onSelected: () => changeDesktopVolume(-0.05),
        ),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t('desktop_song_detail'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyL, meta: true),
          onSelected: openDesktopNowPlaying,
        ),
        PlatformMenuItem(
          label: t('desktop_floating_lyric'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyL, meta: true, shift: true),
          onSelected: () => unawaited(toggleDesktopFloatingLyric()),
        ),
        PlatformMenuItem(
          label: t('player_queue'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyP, meta: true, shift: true),
          onSelected: toggleDesktopQueue,
        ),
      ]),
    ]),
    PlatformMenu(label: t('desktop_menu_view'), menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t(sidebarCollapsed ? 'desktop_sidebar_show' : 'desktop_sidebar_hide'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyS, meta: true, control: true),
          onSelected: toggleSidebar,
        ),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t('nav_search'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyF, meta: true),
          onSelected: openDesktopSearch,
        ),
        for (final (i, m) in pages.indexed)
          PlatformMenuItem(
            label: t(m.id),
            shortcut: SingleActivator(
              [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4][i],
              meta: true,
            ),
            onSelected: () => setNavActiveId(m.id),
          ),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t('desktop_back'),
          shortcut: const SingleActivator(LogicalKeyboardKey.bracketLeft, meta: true),
          onSelected: unawaitedBack,
        ),
      ]),
      if (PlatformProvidedMenuItem.hasMenu(PlatformProvidedMenuItemType.toggleFullScreen))
        const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.toggleFullScreen),
    ]),
    PlatformMenu(label: t('desktop_menu_window'), menus: [
      if (PlatformProvidedMenuItem.hasMenu(PlatformProvidedMenuItemType.minimizeWindow))
        const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.minimizeWindow),
      if (PlatformProvidedMenuItem.hasMenu(PlatformProvidedMenuItemType.zoomWindow))
        const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.zoomWindow),
      if (PlatformProvidedMenuItem.hasMenu(PlatformProvidedMenuItemType.arrangeWindowsInFront))
        const PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.arrangeWindowsInFront),
    ]),
  ];
}
