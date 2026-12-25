import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter/widgets.dart';

import '../../components/page_content.dart';
import '../../core/local_music.dart' show LocalMusicLibrary;
import '../../theme/tokens/tokens.dart';
import '../drop_import.dart' show DesktopDropTarget;
import '../song_row.dart' show desktopSongSelection;
import 'content_frame.dart';
import 'controls.dart';
import 'desktop_navigation.dart';
import 'shortcuts.dart';
import 'settings_window.dart';
import 'sidebar.dart';
import 'player_bar.dart';
import 'queue_panel.dart';
import 'title_bar.dart';

/// 桌面版（Windows / Linux / macOS）的窗口外壳，通过 MaterialApp.builder 套在根导航器外面。
/// 布局采用网易云音乐等国内 PC 音乐播放器用户熟悉的三段式（见 design-principles.md › Familiarity）：
///
/// ```
/// ┌────────────┬──────────────────────────────────────────────────────┐
/// │ ●●● / 图标 │ ‹  [🔍 搜索            ]  ………… 可拖动 …………   ⚙  – ▢ ✕ │  ← 顶栏
/// │ 首页       ├──────────────────────────────────────────────────────┤
/// │ 排行榜     │                                                      │
/// │ 收藏       │          内容区：根导航器里的页面                    │
/// │ 我的列表 ＋│          （首页各分页、歌单详情……）                    │
/// │  · 列表…   │                                              ┌───────┤
/// │            │                                              │ 队列  │
/// ├────────────┴──────────────────────────────────────────────┴───────┤
/// │ [封面] 歌名 ♡ │      ⟳  ⏮  ( ▶ )  ⏭  词      │   🔊 ━━━   ☰           │  ← 播放条
/// └────────────────────────────────────────────────────────────────────┘
/// ```
///
/// 侧边栏、顶栏与播放条常驻，推入的页面只占内容区。「正在播放」打开时侧边栏与顶栏让开，
/// 由它铺满播放条以上的整个窗口；播放队列是从右侧滑出的抽屉。
/// 背景（主题背景图或正在播放歌曲的封面）铺满整个窗口，内容区中的页面按窗口坐标对齐同一张背景（见 [DesktopContentFrame]）。
/// macOS 上还负责生成系统菜单栏。
class DesktopShell extends StatefulWidget {
  final Widget child;
  const DesktopShell({super.key, required this.child});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  final _focusNode = FocusNode(debugLabel: 'DesktopShell');
  late final _shortcuts = DesktopShortcuts(shellFocus: _focusNode, toggleSidebar: _toggleSidebar);

  /// 用户手动收起 / 展开侧边栏的选择；窗口宽度跨过自动收起阈值时清空，恢复自动行为。
  bool? _userCollapsed;
  bool? _lastAutoCollapsed;
  bool _collapsed = false;

  void _toggleSidebar() => setState(() => _userCollapsed = !_collapsed);

  @override
  void initState() {
    super.initState();
    DesktopNavigation.instance.init();
    HardwareKeyboard.instance.addHandler(_shortcuts.handle);
    // 启动 3 秒后在后台扫描本地音乐（音乐文件夹与下载目录），之后由文件夹监视自动更新。
    Future.delayed(const Duration(seconds: 3), LocalMusicLibrary.instance.ensureLoaded);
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

    final sidebarWidth = _collapsed ? DesktopMetrics.sidebarCollapsed : DesktopMetrics.sidebar;
    const topBar = DesktopMetrics.titleBar;
    const playerBar = DesktopMetrics.playerBar;
    final duration = MuseloMotion.of(context, MuseloMotion.standard);
    const curve = MuseloMotion.standardCurve;
    // macOS 收起侧边栏后红绿灯按钮会伸进顶栏，顶栏左侧需让出这段宽度。
    final topLeadingInset = isMacDesktop ? (DesktopMetrics.trafficLights - sidebarWidth).clamp(0.0, double.infinity) : 0.0;

    // 外壳位于导航器之外，没有页面提供的 Material；补一层透明 Material，文字才有默认样式。
    Widget shell = Focus(
      focusNode: _focusNode,
      autofocus: true,
      child: Listener(
        // 鼠标侧键「后退」：与浏览器、文件管理器一样返回上一页。
        onPointerDown: (e) {
          if (e.buttons & kBackMouseButton != 0) unawaitedBack();
        },
        child: ValueListenableBuilder<bool>(
          valueListenable: desktopNowPlayingOpen,
          builder: (context, nowPlaying, _) {
            final contentLeft = nowPlaying ? 0.0 : sidebarWidth;
            final contentTop = nowPlaying ? 0.0 : topBar;
            return Stack(children: [
              // 整窗背景：主题背景图（或正在播放的封面）与主题底色；SizeView 也在这里测量窗口。
              const Positioned.fill(child: PageContent(bottomSafeArea: false, child: SizedBox.expand())),
              AnimatedPositioned(
                duration: duration,
                curve: curve,
                left: contentLeft,
                top: contentTop,
                right: 0,
                bottom: playerBar,
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (context, c) => MediaQuery(
                      data: media.copyWith(
                        size: c.biggest,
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
              ),
              AnimatedPositioned(
                duration: duration,
                curve: curve,
                left: sidebarWidth,
                top: nowPlaying ? -topBar : 0,
                right: 0,
                height: topBar,
                child: IgnorePointer(
                  ignoring: nowPlaying,
                  child: AnimatedOpacity(
                    duration: duration,
                    opacity: nowPlaying ? 0 : 1,
                    child: DesktopTitleBar(leadingInset: topLeadingInset),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration: duration,
                curve: curve,
                left: nowPlaying ? -sidebarWidth : 0,
                top: 0,
                bottom: playerBar,
                width: sidebarWidth,
                child: IgnorePointer(
                  ignoring: nowPlaying,
                  child: AnimatedOpacity(
                    duration: duration,
                    opacity: nowPlaying ? 0 : 1,
                    child: DesktopSidebar(collapsed: _collapsed, onToggle: _toggleSidebar),
                  ),
                ),
              ),
              const Positioned(left: 0, right: 0, bottom: 0, height: playerBar, child: DesktopPlayerBar()),
              Positioned.fill(child: DesktopQueuePanel(top: nowPlaying ? 0 : topBar, bottom: playerBar)),
              // 设置窗口本身不占布局位置，打开时画在根 Overlay 上。
              const DesktopSettingsWindow(),
            ]);
          },
        ),
      ),
    );

    // 支持把文件夹或歌曲文件拖进窗口导入（文件夹新建同名歌单，歌曲加入播放列表）。
    shell = DesktopDropTarget(child: shell);
    shell = Material(type: MaterialType.transparency, child: shell);
    // 设了行高的文字，多出的行距上下平分（默认按字体上下伸比例分配，文字会偏下）。
    // 配合随包字体重设过的垂直度量，按钮、行、输入框里的文字都能上下居中。
    shell = DefaultTextHeightBehavior(
      textHeightBehavior: const TextHeightBehavior(leadingDistribution: TextLeadingDistribution.even),
      child: shell,
    );
    if (isMacDesktop) {
      // 「歌曲」菜单项随列表中的选中行启用 / 禁用：选中变化时只重建菜单栏，不重建窗口内容（child）。
      shell = ListenableBuilder(
        listenable: desktopSongSelection,
        child: shell,
        builder: (context, child) => PlatformMenuBar(
          menus: buildMacMenus(context, sidebarCollapsed: _collapsed, toggleSidebar: _toggleSidebar),
          child: child!,
        ),
      );
    }
    return shell;
  }
}
