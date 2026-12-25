import '../../core/platform_availability.dart' show platformSourceInstalled;
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../screens/home/views/search/header_bar/search_input.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/platform_features.dart';
import 'controls.dart';
import 'desktop_navigation.dart';
import 'settings_window.dart';
import 'sidebar.dart' show DesktopDragArea;
import 'window_buttons.dart';

/// 桌面顶栏：隐藏系统标题栏后由它兼任窗口标题栏，按网易云音乐的布局排列：
///
/// ```
/// ‹   [🔍 搜索歌曲或歌单         ]   ……………… 可拖动 ………………   ⚙   – ▢ ✕
/// ```
///
/// 返回按钮在最左；全局搜索框紧随其后，任何页面都能直接输入（⌘F / Ctrl+F 聚焦）；设置按钮在右上角（打开设置窗口），
/// Windows / Linux 在最右侧画窗口按钮。空白处可拖动窗口、双击最大化。播放控制在底部播放条（player_bar.dart）。
class DesktopTitleBar extends StatelessWidget {
  /// 左侧额外让出的宽度（macOS 侧边栏收起时红绿灯按钮会伸进顶栏）。
  final double leadingInset;
  const DesktopTitleBar({super.key, this.leadingInset = 0});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final showWindowButtons = !isMacDesktop;
    return SizedBox(
      height: DesktopMetrics.titleBar,
      child: Stack(children: [
        const Positioned.fill(child: DesktopDragArea(child: SizedBox.expand())),
        LayoutBuilder(builder: (context, c) {
          final searchWidth = (c.maxWidth * 0.34).clamp(200.0, 320.0);
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 16 + leadingInset),
            Center(
              child: ValueListenableBuilder<int>(
                valueListenable: DesktopNavigation.instance.revision,
                builder: (context, _, _) => DesktopIconButton(
                  label: context.t('desktop_back'),
                  shortcut: isMacDesktop ? shortcutLabel('[') : shortcutLabel('←', primary: false, alt: true),
                  onTap: DesktopNavigation.instance.canGoBack ? unawaitedBack : null,
                  child: Icon(CupertinoIcons.chevron_left, size: 16, color: theme.tokens.label),
                ),
              ),
            ),
            const SizedBox(width: 12),
            // 在线搜索由平台源提供，没有平台源时不显示搜索框。
            ValueListenableBuilder<bool>(
              valueListenable: platformSourceInstalled,
              builder: (context, available, _) =>
                  available ? Center(child: SizedBox(width: searchWidth, child: const _TopSearchField())) : const SizedBox.shrink(),
            ),
            const Spacer(),
            Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: desktopSettingsVisible,
                // Linux：与右侧 24px 圆形窗口按钮同尺寸、同间距（中心距 34），排成一组；
                // Windows：窗口按钮占满顶栏高度，齿轮与其图标位于同一条顶栏中线上。
                builder: (context, open, _) => DesktopIconButton(
                  label: context.t('nav_setting'),
                  shortcut: shortcutLabel(','),
                  active: open,
                  onTap: openDesktopSettings,
                  size: isLinuxPlatform ? 24 : 30,
                  circle: isLinuxPlatform,
                  child: Icon(CupertinoIcons.gear_alt, size: isLinuxPlatform ? 15 : 17, color: theme.tokens.labelSecondary),
                ),
              ),
            ),
            SizedBox(width: isWindowsPlatform ? 8 : isLinuxPlatform ? 10 : 16),
            if (showWindowButtons)
              isWindowsPlatform ? const DesktopWindowButtons() : const Center(child: DesktopWindowButtons()),
          ]);
        }),
      ]),
    );
  }
}

/// 顶栏全局搜索框：窗口中唯一的搜索输入，经 [DesktopSearchBridge] 交给搜索页（搜索页未打开时先切过去）。
/// Esc：有文字时清空，没有文字时让出焦点。
class _TopSearchField extends StatelessWidget {
  const _TopSearchField();

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            final input = DesktopSearchBridge.key.currentState;
            if (input == null) return;
            if (input.text.isNotEmpty) {
              input.clear();
            } else {
              input.blur();
            }
          },
        },
        child: SearchInput(
          key: DesktopSearchBridge.key,
          onChangeText: DesktopSearchBridge.change,
          onSubmit: DesktopSearchBridge.submit,
          onBlur: DesktopSearchBridge.blurred,
          onTouchStart: DesktopSearchBridge.touched,
        ),
      );
}
