import '../../core/platform_availability.dart' show desktopNavMenus;
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../components/common/modal_host.dart' show MuseloModalHostState;
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../core/common.dart' show setNavActiveId;
import '../../core/player/player.dart';
import '../../lang/i18n.dart';
import '../../store/player/state.dart';
import '../../utils/tools.dart' show openUrl;
import '../../utils/version.dart' show projectHomeUrl, projectIssuesUrl;
import '../window.dart';
import 'controls.dart';
import 'desktop_navigation.dart';
import 'settings_window.dart' show closeFocusedDesktopSettings, openDesktopSettings;
import 'player_bar.dart' show changeDesktopVolume, openDesktopNowPlaying, toggleDesktopFloatingLyric;
import 'queue_panel.dart' show desktopQueueVisible, toggleDesktopQueue;
import 'song_menu.dart';

bool get _hasMusic => legacyTruthy(playerState.musicInfo['id']);

/// 打开第 [i] 个侧边栏页面（Ctrl+数字键）；超出范围时忽略。设置不占数字键，用 ⌘, / Ctrl+,。
void _openNav(int i) {
  final pages = desktopNavMenus;
  if (i < pages.length) setNavActiveId(pages[i].id);
}

/// 桌面全局快捷键，通过 [HardwareKeyboard] 的全局 handler 接收按键，返回 true 表示已处理。
///
/// Windows / Linux 的全部快捷键都在这里处理；macOS 带修饰键的快捷键都挂在菜单栏上（HIG：每个命令都应能在菜单栏找到），
/// 由系统菜单分发，这里只处理不带修饰键的空格、Esc 和媒体键，避免重复触发。
/// 焦点在文本框里时不拦截（空格、方向键都属于输入），有弹窗时让位给弹窗；媒体键不受这两条限制。
class DesktopShortcuts {
  final FocusNode shellFocus;
  final VoidCallback toggleSidebar;
  DesktopShortcuts({required this.shellFocus, required this.toggleSidebar});

  /// 键盘焦点是否在文本输入框内。
  static bool get _typing {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    return context.widget is EditableText || context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// 焦点不在按钮、滑条等控件上；否则空格应由控件当作「按下」处理。
  bool get _focusIdle {
    final f = FocusManager.instance.primaryFocus;
    return f == null || f is FocusScopeNode || identical(f, shellFocus);
  }

  /// 处理一次按键（含长按重复）。导航、开关类操作忽略重复事件，音量调节允许重复。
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
      // 设置窗口是活动窗口时 Esc 只关闭它，不能同时让主窗口后退。
      if (!repeat && closeFocusedDesktopSettings()) return true;
      // 播放队列抽屉开着时，Esc 先关闭它。
      if (desktopQueueVisible.value) {
        if (!repeat) desktopQueueVisible.value = false;
        return true;
      }
      if (repeat || !DesktopNavigation.instance.canGoBack) return false;
      unawaitedBack();
      return true;
    }
    if (isMacDesktop) return false;

    // —— 以下仅 Windows / Linux ——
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

/// 「编辑」菜单项的动作：把剪切 / 拷贝 / 粘贴等命令交给当前焦点（文本框）处理。
/// macOS 上 Flutter 先收到 ⌘C 等按键：焦点在文本框里时文本框自己的快捷键已处理，系统菜单不会再触发，不会重复执行；
/// 只有用鼠标从菜单栏点选时才走到这里。焦点不在文本框时找不到对应 Action，什么也不做。
void _editIntent<T extends Intent>(T intent) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context != null) Actions.maybeInvoke<T>(context, intent);
}

/// 生成 macOS 菜单栏：应用、文件、编辑、歌曲、控制、显示、窗口、帮助（menus.md › 菜单栏的标准顺序）。
/// 带修饰键的快捷键都登记在这里，由系统负责分发与显示。Windows / Linux 没有菜单栏，不调用它。
List<PlatformMenuItem> buildMacMenus(BuildContext context, {required bool sidebarCollapsed, required VoidCallback toggleSidebar}) {
  final t = context.t;
  final pages = desktopNavMenus;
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
    PlatformMenu(label: t('desktop_menu_file'), menus: [
      // 设置窗口是活动窗口时 ⌘W 只关闭它（原生菜单截获了 ⌘W，到不了面板里的快捷键）；否则关闭主窗口。
      // macOS 关窗口按设置处理：默认隐藏窗口、音乐继续播放（与红色关闭按钮相同，见 DesktopWindow._handleClose）。
      PlatformMenuItem(
        label: t('desktop_menu_close_window'),
        shortcut: const SingleActivator(LogicalKeyboardKey.keyW, meta: true),
        onSelected: () {
          if (closeFocusedDesktopSettings()) return;
          DesktopWindow.instance.close();
        },
      ),
    ]),
    PlatformMenu(label: t('desktop_menu_edit'), menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t('desktop_menu_undo'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyZ, meta: true),
          onSelected: () => _editIntent(const UndoTextIntent(SelectionChangedCause.keyboard)),
        ),
        PlatformMenuItem(
          label: t('desktop_menu_redo'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true),
          onSelected: () => _editIntent(const RedoTextIntent(SelectionChangedCause.keyboard)),
        ),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t('desktop_menu_cut'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyX, meta: true),
          onSelected: () => _editIntent(CopySelectionTextIntent.cut(SelectionChangedCause.keyboard)),
        ),
        PlatformMenuItem(
          label: t('desktop_menu_copy'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyC, meta: true),
          onSelected: () => _editIntent(CopySelectionTextIntent.copy),
        ),
        PlatformMenuItem(
          label: t('desktop_menu_paste'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyV, meta: true),
          onSelected: () => _editIntent(const PasteTextIntent(SelectionChangedCause.keyboard)),
        ),
        PlatformMenuItem(
          label: t('desktop_menu_select_all'),
          shortcut: const SingleActivator(LogicalKeyboardKey.keyA, meta: true),
          onSelected: () => _editIntent(const SelectAllTextIntent(SelectionChangedCause.keyboard)),
        ),
      ]),
    ]),
    // 「歌曲」：作用于列表中选中的那首歌，行为与右键菜单相同（见 song_menu.dart）；没有选中时全部禁用。
    // 当前页面的右键菜单里没有的项，点了也不做事（例如在线歌曲没有「在文件夹中显示」）。
    PlatformMenu(label: t('desktop_menu_song'), menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(label: t('play'), onSelected: desktopHasSelectedSong ? desktopPlaySelectedSong : null),
        PlatformMenuItem(
          label: t(desktopSongMenuPlayLater),
          onSelected: desktopHasSelectedSong ? () => desktopSelectedSongAction(desktopSongMenuPlayLater) : null,
        ),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t(desktopSongMenuAddTo),
          onSelected: desktopHasSelectedSong ? () => desktopSelectedSongAction(desktopSongMenuAddTo) : null,
        ),
        PlatformMenuItem(
          label: t(desktopSongMenuDownload),
          onSelected: desktopSelectedSongDownloadable ? () => desktopSelectedSongAction(desktopSongMenuDownload) : null,
        ),
        PlatformMenuItem(
          label: t(desktopSongMenuShare),
          onSelected: desktopHasSelectedSong ? () => desktopSelectedSongAction(desktopSongMenuShare) : null,
        ),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t(desktopSongMenuShowInFolder),
          onSelected: desktopSelectedSongIsFile ? () => desktopSelectedSongAction(desktopSongMenuShowInFolder) : null,
        ),
      ]),
    ]),
    PlatformMenu(label: t('desktop_menu_controls'), menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(
          label: t('desktop_menu_play_pause'),
          // 不给菜单项挂空格快捷键：macOS 菜单的按键等价会抢在文本框之前，搜索框里就打不出空格。
          // 空格播放 / 暂停由 [DesktopShortcuts] 处理（焦点不在输入框时）。
          onSelected: () => _hasMusic ? togglePlay() : null,
        ),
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
    // 「帮助」：项目主页（使用说明在那里）、反馈问题，以及设置中的「关于」页。
    PlatformMenu(label: t('desktop_menu_help'), menus: [
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(label: t('desktop_menu_help_item'), onSelected: () => unawaited(openUrl(projectHomeUrl))),
        PlatformMenuItem(label: t('desktop_menu_report_issue'), onSelected: () => unawaited(openUrl(projectIssuesUrl))),
      ]),
      PlatformMenuItemGroup(members: [
        PlatformMenuItem(label: t('setting_about'), onSelected: () => openDesktopSettings('about')),
      ]),
    ]),
  ];
}
