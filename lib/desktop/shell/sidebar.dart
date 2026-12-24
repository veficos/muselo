import '../../core/platform_availability.dart' show platformSourceInstalled, visibleNavMenus, desktopNavMenus;
import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/icon.dart' show styledIcon;
import '../../components/common/drag_reorder.dart';
import '../../components/common/my_list_icon.dart' show isSystemListId, myListIcon, myListName;
import '../../core/list.dart' show moveUserList;
import '../../components/common/user_list_prompt.dart' show promptCreateUserList;
import '../../config/constant.dart';
import '../../core/common.dart' show setNavActiveId;
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' show localMusicScreenActive, popToHomeScreen, showLocalMusicScreen;
import '../../screens/local_music/desktop.dart' show desktopLocalMusicOpen;
import '../../screens/home/views/mylist/my_list/index.dart' show MyList, MyListState;
import '../../screens/home/views/mylist/index.dart' show myListOpenedId, requestOpenMyList, requestCloseMyList;
import '../../store/common/hook.dart';
import '../../store/common/state.dart' show commonState;
import '../../store/list/hook.dart';
import '../../store/list/state.dart' show listState;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../window.dart';
import 'controls.dart';

const _navIcons = <String, (IconData, IconData)>{
  'nav_songlist': (CupertinoIcons.house, CupertinoIcons.house_fill),
  'nav_top': (CupertinoIcons.chart_bar, CupertinoIcons.chart_bar_fill),
  'nav_love': (CupertinoIcons.square_stack, CupertinoIcons.square_stack_fill),
};

/// 桌面侧边栏：贴着窗口左缘、从顶到播放条的一整列（网易云音乐 / Apple Music 的侧栏布局）。
///
/// 自上而下：与顶栏同高的拖动区（macOS 留给红绿灯按钮，Windows / Linux 放应用图标与名称）、
/// 页面入口（首页、排行榜、收藏、本地音乐）、「我的列表」分组（标题右侧「＋」新建列表，可折叠；点按列表直接打开）。
/// 搜索框与设置在顶栏，播放控制在底部播放条；侧边栏底部不放关键操作（sidebars.md › Best practices）。
/// 收起时变成只有图标的窄栏，名称改由悬停提示给出；窗口变窄时自动收起。
class DesktopSidebar extends StatefulWidget {
  final bool collapsed;
  final VoidCallback onToggle;
  const DesktopSidebar({super.key, required this.collapsed, required this.onToggle});

  @override
  State<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends State<DesktopSidebar> {
  bool _listsExpanded = true;

  /// 侧边栏列表右键菜单及其弹窗（导入、导出、重命名、删除等）；弹窗画在根 Overlay 上，这里本身不占位置。
  final _listMenuHost = GlobalKey<MyListState>();

  /// 自建列表按住拖动调整顺序（「播放列表」「我的收藏」固定在最前，不参与）。
  final _reorder = DragReorderGroup(onReorder: (id, index) => unawaited(moveUserList(id, index)));
  final _rowKeys = <String, GlobalKey>{};

  @override
  void dispose() {
    _reorder.dispose();
    super.dispose();
  }

  Widget _listRow(BuildContext context, Map<String, dynamic> list, {required bool active, required bool reorderable}) {
    final String id = list['id'];
    Widget row({required bool interactive}) => _SidebarRow(
          icon: (myListIcon(context, id).$1, myListIcon(context, id).$1),
          iconColor: myListIcon(context, id).$2,
          label: myListName(context, list),
          active: active,
          collapsed: false,
          onTap: !interactive
              ? () {}
              : () {
                  unawaited(popToHomeScreen());
                  setNavActiveId('nav_love');
                  requestOpenMyList(id);
                },
          // 右键：与列表页「⋯」相同的菜单（重命名、导入、导出、删除列表等）。
          onSecondaryTap: !interactive
              ? null
              : (pos) {
                  final index = listState.allList.indexWhere((l) => l['id'] == id);
                  if (index >= 0) _listMenuHost.currentState?.showMenu(list, index, anchor: pos & Size.zero);
                },
        );
    if (!reorderable) return KeyedSubtree(key: ValueKey(id), child: row(interactive: true));
    return LayoutBuilder(
      key: _rowKeys.putIfAbsent(id, GlobalKey.new),
      builder: (context, constraints) => DragReorderItem(
        group: _reorder,
        id: id,
        axis: Axis.vertical,
        feedback: SizedBox(width: constraints.maxWidth, child: row(interactive: false)),
        child: row(interactive: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final collapsed = widget.collapsed;
    return Container(
      decoration: BoxDecoration(
        color: theme.tokens.fill,
        border: Border(right: BorderSide(color: theme.tokens.separator, width: 0.5)),
      ),
      child: NavActiveIdBuilder(
        builder: (context, activeId) => ListenableBuilder(
          listenable: Listenable.merge([myListOpenedId, desktopLocalMusicOpen, platformSourceInstalled]),
          builder: (context, _) {
            final openedListId = myListOpenedId.value;
            final localOpen = desktopLocalMusicOpen.value;
            final listOpen = activeId == 'nav_love' && openedListId != null;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox.shrink(child: MyList(key: _listMenuHost, popup: false)),
              _TopStrip(collapsed: collapsed, onToggle: widget.onToggle),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(collapsed ? 10 : 12, 4, collapsed ? 10 : 12, 16),
                  children: [
                    // 「收藏」不单独占一行：歌单直接列在下面；只有收起成图标栏（不显示歌单）时保留它作为歌单入口。
                    for (final (i, m) in [...desktopNavMenus, if (collapsed) ...visibleNavMenus.where((m) => m.id == 'nav_love')].indexed)
                      _SidebarRow(
                        icon: _navIcons[m.id]!,
                        label: context.t(m.id),
                        shortcut: m.id == 'nav_love' ? null : shortcutLabel('${i + 1}'),
                        active: !localOpen && m.id == activeId && !(m.id == 'nav_love' && listOpen),
                        collapsed: collapsed,
                        onTap: () {
                          // 本地音乐页盖在上面时先关掉它。
                          unawaited(popToHomeScreen());
                          // 列表打开时再点「收藏」：回到列表网格。
                          if (m.id == 'nav_love' && listOpen) requestCloseMyList();
                          setNavActiveId(m.id);
                        },
                      ),
                    // 本地音乐：PC 上扫描音乐文件夹与下载目录（core/local_music.dart），推入歌曲表格页
                    _SidebarRow(
                      icon: (CupertinoIcons.music_albums, CupertinoIcons.music_albums_fill),
                      label: context.t('local_music_nav'),
                      active: localOpen,
                      collapsed: collapsed,
                      onTap: () {
                        // 高亮跟随路由：页面出栈（返回、切到其它分区或歌单）时就取消，不等页面 dispose——
                        // 页面在退出转场后才释放，期间侧边栏会误显示「本地音乐」仍被选中。
                        desktopLocalMusicOpen.value = true;
                        unawaited(showLocalMusicScreen(commonState.componentIds[ComponentIds.home]).whenComplete(() {
                          desktopLocalMusicOpen.value = localMusicScreenActive;
                        }));
                      },
                    ),
                    if (!collapsed)
                      MyListsBuilder(
                        builder: (context, lists) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          _SectionHeader(
                            title: context.t('desktop_sidebar_lists'),
                            expanded: _listsExpanded,
                            onToggle: () => setState(() => _listsExpanded = !_listsExpanded),
                            onAdd: () => unawaited(promptCreateUserList(context, listState.userList.length)),
                          ),
                          if (_listsExpanded)
                            ListenableBuilder(
                              listenable: _reorder,
                              builder: (context, _) {
                                final system = [for (final l in lists) if (isSystemListId(l['id'])) l];
                                final byId = {for (final l in lists) if (!isSystemListId(l['id'])) l['id'] as String: l};
                                final user = [for (final id in _reorder.order(byId.keys.toList())) byId[id]!];
                                bool active(Map<String, dynamic> l) => !localOpen && listOpen && openedListId == l['id'];
                                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                  for (final l in system) _listRow(context, l, active: active(l), reorderable: false),
                                  for (final l in user) _listRow(context, l, active: active(l), reorderable: true),
                                ]);
                              },
                            ),
                        ]),
                      ),
                  ],
                ),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// 分组标题：「我的列表」，悬停时显示折叠箭头与「＋」新建列表（Finder / Music 侧栏的分组标题）。
class _SectionHeader extends StatefulWidget {
  final String title;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onAdd;
  const _SectionHeader({required this.title, required this.expanded, required this.onToggle, required this.onAdd});
  @override
  State<_SectionHeader> createState() => _SectionHeaderState();
}

class _SectionHeaderState extends State<_SectionHeader> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(10, 18, 2, 4),
        child: Row(children: [
          Expanded(
            child: Semantics(
              button: true,
              expanded: widget.expanded,
              label: widget.title,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onToggle,
                child: Row(children: [
                  Flexible(
                    child: DesktopText(widget.title, size: 11, fontWeight: MuseloType.semibold, color: tokens.labelTertiary, numberOfLines: 1),
                  ),
                  const SizedBox(width: 4),
                  AnimatedOpacity(
                    opacity: _hover || !widget.expanded ? 1 : 0,
                    duration: const Duration(milliseconds: 120),
                    child: Icon(widget.expanded ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_right, size: 10, color: tokens.labelTertiary),
                  ),
                ]),
              ),
            ),
          ),
          DesktopIconButton(
            label: context.t('list_create'),
            size: 24,
            onTap: widget.onAdd,
            child: Icon(CupertinoIcons.add, size: 13, color: tokens.labelSecondary),
          ),
        ]),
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
          Expanded(child: DesktopText('Muselo', size: 13, fontWeight: MuseloType.semibold, color: theme.tokens.label, numberOfLines: 1)),
          toggle,
        ]),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: DesktopMetrics.titleBar,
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

  /// 右键：参数为指针的全局位置（列表行弹出列表菜单）。
  final void Function(Offset position)? onSecondaryTap;
  const _SidebarRow({
    required this.icon,
    required this.label,
    required this.active,
    required this.collapsed,
    required this.onTap,
    this.iconColor,
    this.shortcut,
    this.onSecondaryTap,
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
        mouseCursor: MouseCursor.defer, // 侧边栏行用箭头指针，手形只给链接（HIG › Pointers）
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
          onSecondaryTapUp: widget.onSecondaryTap == null ? null : (d) => widget.onSecondaryTap!(d.globalPosition),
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
                        child: DesktopText(
                          widget.label,
                          size: 13,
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
