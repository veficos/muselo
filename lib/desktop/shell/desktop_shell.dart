import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter/widgets.dart';

import '../../components/page_content.dart';
import 'content_frame.dart';
import 'controls.dart';
import 'desktop_navigation.dart';
import 'shortcuts.dart';
import 'settings_window.dart';
import 'sidebar.dart';
import 'title_bar.dart';

/// 桌面版（Windows / Linux / macOS）的窗口外壳，套在根导航器外面（MaterialApp.builder）。
///
/// ```
/// ┌────────────┬──────────────────────────────────────────────────────┐
/// │ ●●● / 图标 │ ‹  ⏮ ▶ ⏭  [封面 歌名 — 歌手 / 歌词 ━━━━]  ⟳ ❝ 🔊━━  – ▢ ✕ │  ← 标题栏 = 播放工具栏
/// │ [ 搜索   ] ├──────────────────────────────────────────────────────┤
/// │ 首页       │                                                      │
/// │ 排行榜     │          内容区：根导航器里的页面                    │
/// │ 收藏       │          （首页各分页、歌单详情、播放详情……）          │
/// │ 我的列表   │                                                      │
/// │  · 列表…   │                                                      │
/// │ 设置       │                                                      │
/// └────────────┴──────────────────────────────────────────────────────┘
/// ```
///
/// 侧边栏和标题栏常驻，推入的页面只占内容区，所以在任何页面都能控制播放、切换页面。
/// 背景（主题背景图或正在播放的封面）铺满整个窗口，内容区里的页面按窗口坐标对齐同一张背景。
class DesktopShell extends StatefulWidget {
  final Widget child;
  const DesktopShell({super.key, required this.child});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  final _focusNode = FocusNode(debugLabel: 'DesktopShell');
  late final _shortcuts = DesktopShortcuts(shellFocus: _focusNode, toggleSidebar: _toggleSidebar);

  /// 用户手动收起 / 展开侧边栏的选择；窗口宽度跨过自动收起的阈值时清空，恢复自动。
  bool? _userCollapsed;
  bool? _lastAutoCollapsed;
  bool _collapsed = false;

  void _toggleSidebar() => setState(() => _userCollapsed = !_collapsed);

  @override
  void initState() {
    super.initState();
    DesktopNavigation.instance.init();
    HardwareKeyboard.instance.addHandler(_shortcuts.handle);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_shortcuts.handle);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final window = media.size;
    final autoCollapsed = window.width < DesktopMetrics.sidebarAutoCollapse;
    if (_lastAutoCollapsed != null && _lastAutoCollapsed != autoCollapsed) _userCollapsed = null;
    _lastAutoCollapsed = autoCollapsed;
    _collapsed = _userCollapsed ?? autoCollapsed;

    const inset = DesktopMetrics.inset;
    final sidebarWidth = _collapsed ? DesktopMetrics.sidebarCollapsed : DesktopMetrics.sidebar;
    final contentLeft = inset + sidebarWidth + 4;
    const contentTop = DesktopMetrics.titleBar;
    final contentSize = Size((window.width - contentLeft).clamp(0, double.infinity), (window.height - contentTop).clamp(0, double.infinity));

    // 外壳在导航器之外，没有页面提供的 Material：补上透明 Material，文字才有默认样式。
    Widget shell = Focus(
      focusNode: _focusNode,
      autofocus: true,
      child: Listener(
        // 鼠标侧键「后退」：和浏览器、文件管理器一样返回上一页。
        onPointerDown: (e) {
          if (e.buttons & kBackMouseButton != 0) unawaitedBack();
        },
        child: Stack(children: [
          // 整窗背景：主题背景图（或正在播放的封面）与主题底色，SizeView 也在这里测量窗口。
          const Positioned.fill(child: PageContent(bottomSafeArea: false, child: SizedBox.expand())),
          Positioned(
            left: contentLeft,
            top: contentTop,
            width: contentSize.width,
            height: contentSize.height,
            child: ClipRect(
              child: MediaQuery(
                data: media.copyWith(
                  size: contentSize,
                  padding: EdgeInsets.zero,
                  viewPadding: EdgeInsets.zero,
                  viewInsets: EdgeInsets.zero,
                ),
                child: DesktopContentFrame(
                  origin: Offset(contentLeft, contentTop),
                  windowSize: window,
                  child: widget.child,
                ),
              ),
            ),
          ),
          Positioned(
            left: inset + sidebarWidth,
            top: 0,
            right: 0,
            height: DesktopMetrics.titleBar,
            child: const DesktopTitleBar(),
          ),
          Positioned(
            left: inset,
            top: inset,
            bottom: inset,
            width: sidebarWidth,
            child: DesktopSidebar(collapsed: _collapsed, onToggle: _toggleSidebar),
          ),
          // 设置窗口：自身不占位置，打开时画在根 Overlay 上。
          const DesktopSettingsWindow(),
        ]),
      ),
    );

    shell = Material(type: MaterialType.transparency, child: shell);
    if (isMacDesktop) {
      shell = PlatformMenuBar(
        menus: buildMacMenus(context, sidebarCollapsed: _collapsed, toggleSidebar: _toggleSidebar),
        child: shell,
      );
    }
    return shell;
  }
}
