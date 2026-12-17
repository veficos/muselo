import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/icon.dart' show styledIcon;
import '../../components/common/my_list_icon.dart' show myListIcon, myListName;
import '../../components/common/text.dart';
import '../../components/glass/glass.dart';
import '../../config/constant.dart';
import '../../core/common.dart' show setNavActiveId;
import '../../lang/i18n.dart';
import '../../screens/home/views/mylist/index.dart' show myListOpenedId, requestOpenMyList, requestCloseMyList;
import '../../store/common/hook.dart';
import '../../store/list/hook.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../window.dart';
import 'controls.dart';
import 'desktop_navigation.dart' show openDesktopSearch;
import 'settings_window.dart';

const _navIcons = <String, (IconData, IconData)>{
  'nav_search': (CupertinoIcons.search, CupertinoIcons.search),
  'nav_songlist': (CupertinoIcons.house, CupertinoIcons.house_fill),
  'nav_top': (CupertinoIcons.chart_bar, CupertinoIcons.chart_bar_fill),
  'nav_love': (CupertinoIcons.heart, CupertinoIcons.heart_fill),
  'nav_setting': (CupertinoIcons.gear_alt, CupertinoIcons.gear_alt_fill),
};

/// 打开设置页（侧边栏底部、⌘, / Ctrl+,、macOS 应用菜单共用）。

/// 桌面侧边栏：浮在主题背景上的玻璃面板（Liquid Glass 的浮动侧边栏）。
///
/// 自上而下：标题栏高度的拖动区（macOS 留给红绿灯按钮，Windows / Linux 放应用图标与名称）、
/// 搜索框、三个页面入口、「我的列表」里的各个列表（点按直接打开该列表），最底下是设置。
/// 收起时变成只有图标的窄栏，名称改由悬停提示给出；窗口变窄时自动收起（HIG Sidebars）。
class DesktopSidebar extends StatelessWidget {
  final bool collapsed;
  final VoidCallback onToggle;
  const DesktopSidebar({super.key, required this.collapsed, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return GlassSurface(
      grouped: true,
      radius: MuseloRadius.scaled(16),
      child: NavActiveIdBuilder(
        builder: (context, activeId) => ValueListenableBuilder<Object?>(
          valueListenable: myListOpenedId,
          builder: (context, openedListId, _) {
            final listOpen = activeId == 'nav_love' && openedListId != null;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _TopStrip(collapsed: collapsed, onToggle: onToggle),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 0),
                  children: [
                    // 搜索是一个页面入口（搜索框在搜索页里），不在侧边栏再放一个输入框，免得出现两个搜索框。
                    _SidebarRow(
                      icon: _navIcons['nav_search']!,
                      label: context.t('nav_search'),
                      shortcut: shortcutLabel('F'),
                      active: activeId == 'nav_search',
                      collapsed: collapsed,
                      onTap: openDesktopSearch,
                    ),
                    for (final (i, m) in navMenus.where((m) => m.id != 'nav_setting' && m.id != 'nav_search').indexed)
                      _SidebarRow(
                        icon: _navIcons[m.id]!,
                        label: context.t(m.id),
                        shortcut: shortcutLabel('${i + 1}'),
                        active: m.id == activeId && !(m.id == 'nav_love' && listOpen),
                        collapsed: collapsed,
                        onTap: () {
                          // 列表打开时再点「收藏」：回到列表网格。
                          if (m.id == 'nav_love' && listOpen) requestCloseMyList();
                          setNavActiveId(m.id);
                        },
                      ),
                    if (!collapsed)
                      MyListsBuilder(
                        builder: (context, lists) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(10, 16, 10, 6),
                            child: MuseloText(
                              context.t('desktop_sidebar_lists'),
                              size: 12,
                              fontWeight: MuseloType.semibold,
                              color: theme.tokens.labelTertiary,
                              numberOfLines: 1,
                            ),
                          ),
                          for (final list in lists)
                            _SidebarRow(
                              icon: (myListIcon(context, list['id']).$1, myListIcon(context, list['id']).$1),
                              iconColor: myListIcon(context, list['id']).$2,
                              label: myListName(context, list),
                              active: listOpen && openedListId == list['id'],
                              collapsed: false,
                              onTap: () {
                                setNavActiveId('nav_love');
                                requestOpenMyList(list['id']);
                              },
                            ),
                        ]),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                child: ValueListenableBuilder<bool>(
                  valueListenable: desktopSettingsVisible,
                  builder: (context, open, _) => _SidebarRow(
                    icon: _navIcons['nav_setting']!,
                    label: context.t('nav_setting'),
                    shortcut: shortcutLabel(','),
                    active: open,
                    collapsed: collapsed,
                    onTap: openDesktopSettings,
                  ),
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// 侧边栏顶部、与标题栏同高的一条：可拖动窗口、双击最大化。
class _TopStrip extends StatelessWidget {
  final bool collapsed;
  final VoidCallback onToggle;
  const _TopStrip({required this.collapsed, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final toggle = DesktopIconButton(
      label: context.t(collapsed ? 'desktop_sidebar_show' : 'desktop_sidebar_hide'),
      shortcut: isMacDesktop ? shortcutLabel('S', control: true) : shortcutLabel('S', alt: true),
      onTap: onToggle,
      child: Icon(CupertinoIcons.sidebar_left, size: 17, color: theme.tokens.labelSecondary),
    );
    // macOS：红绿灯按钮在窗口左上角（约 78pt 宽），收起时它们占满窄栏顶部，切换按钮移到下一行。
    final Widget content;
    if (isMacDesktop) {
      content = collapsed
          ? const SizedBox.shrink()
          : Align(alignment: AlignmentDirectional.centerEnd, child: Padding(padding: const EdgeInsetsDirectional.only(end: 10), child: toggle));
    } else if (collapsed) {
      content = Center(child: toggle);
    } else {
      content = Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, end: 10),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: Image.asset('assets/images/muselo-logo.png', width: 20, height: 20, fit: BoxFit.cover),
          ),
          const SizedBox(width: 8),
          Expanded(child: MuseloText('Muselo', size: 13, fontWeight: MuseloType.semibold, color: theme.tokens.label, numberOfLines: 1)),
          toggle,
        ]),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: DesktopMetrics.titleBar - DesktopMetrics.inset,
        child: Stack(children: [
          Positioned.fill(child: DesktopDragArea(child: const SizedBox.expand())),
          Positioned.fill(child: content),
        ]),
      ),
      if (isMacDesktop && collapsed) Padding(padding: const EdgeInsets.only(bottom: 8), child: Center(child: toggle)),
    ]);
  }
}

/// 窗口拖动区：按住拖动移动窗口，双击最大化 / 还原，右键弹出系统窗口菜单（Windows / Linux）。
class DesktopDragArea extends StatelessWidget {
  final Widget child;
  const DesktopDragArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanStart: (_) => DesktopWindow.instance.startDragging(),
        onDoubleTap: () => DesktopWindow.instance.toggleMaximize(),
        onSecondaryTap: isMacDesktop ? null : DesktopWindow.instance.popUpWindowMenu,
        child: child,
      );
}

class _SidebarRow extends StatefulWidget {
  final (IconData, IconData) icon;
  final Color? iconColor;
  final String label;
  final String? shortcut;
  final bool active;
  final bool collapsed;
  final VoidCallback onTap;
  const _SidebarRow({
    required this.icon,
    required this.label,
    required this.active,
    required this.collapsed,
    required this.onTap,
    this.iconColor,
    this.shortcut,
  });
  @override
  State<_SidebarRow> createState() => _SidebarRowState();
}

class _SidebarRowState extends State<_SidebarRow> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final active = widget.active;
    final accent = theme.tokens.accent;
    // macOS 侧边栏：选中行是浅色底，文字仍是标签色，只有图标用强调色。
    final textColor = theme.tokens.label;
    final iconColor = active ? accent : widget.iconColor ?? theme.tokens.labelSecondary;
    final background = active
        ? theme.tokens.glassSelection
        : _hover
            ? theme.tokens.highlight
            : const Color(0x00000000);
    final radius = BorderRadius.circular(8);
    final row = Semantics(
      button: true,
      selected: active,
      label: widget.label,
      hint: widget.shortcut,
      excludeSemantics: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            widget.onTap();
            return null;
          }),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: DesktopFocusRing(
            visible: _focus,
            radius: radius,
            child: AnimatedContainer(
              duration: MuseloMotion.of(context, MuseloMotion.fast),
              height: widget.collapsed ? 40 : 32,
              margin: const EdgeInsets.only(bottom: 2),
              padding: EdgeInsets.symmetric(horizontal: widget.collapsed ? 0 : 10),
              decoration: BoxDecoration(color: background, borderRadius: radius),
              alignment: widget.collapsed ? Alignment.center : AlignmentDirectional.centerStart,
              child: widget.collapsed
                  ? Icon(styledIcon(widget.icon, active), size: 19, color: iconColor)
                  : Row(children: [
                      SizedBox(width: 20, child: Icon(styledIcon(widget.icon, active), size: 16, color: iconColor)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MuseloText(
                          widget.label,
                          size: 14,
                          color: textColor,
                          numberOfLines: 1,
                          fontWeight: active ? MuseloType.semibold : MuseloType.regular,
                        ),
                      ),
                    ]),
            ),
          ),
        ),
      ),
    );
    return widget.collapsed ? DesktopTooltip(message: widget.label, shortcut: widget.shortcut, child: row) : row;
  }
}
