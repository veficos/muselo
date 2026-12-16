import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../components/glass/chrome_inset.dart';
import '../../../components/glass/glass.dart';
import '../../../config/constant.dart';
import '../../../config/legacy_values.dart' show legacyNumber, legacyTruthy;
import '../../../core/common.dart' show setNavActiveId, updateSetting;
import '../../../core/player/player.dart';
import '../../../navigation/navigation.dart';
import '../../../navigation/navigator_key.dart';
import '../../../plugins/player/index.dart' show setVolume;
import '../../../store/common/state.dart';
import '../../../store/player/state.dart';
import '../../../store/setting/state.dart';
import '../../play_detail/index.dart' show requestPlayDetailLyricPage;
import '../components/bottom_chrome.dart' show HomeChromeMetrics, homeBottomToolbar;
import '../components/home_header.dart';
import '../horizontal/main.dart';
import 'player_bar.dart';
import 'sidebar.dart';

const double _gap = 10;

/// 桌面版（Windows / Linux）首页：左侧玻璃侧边栏、右侧内容区、底部常驻播放栏，三块都浮在主题背景上。
/// 内容区与手机横屏共用同一套页面（[Main]），列表多选时的工具栏浮在内容区底部中央。
class DesktopHome extends StatefulWidget {
  const DesktopHome({super.key});
  @override
  State<DesktopHome> createState() => _DesktopHomeState();
}

class _DesktopHomeState extends State<DesktopHome> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    super.dispose();
  }

  /// 正在文本框里输入时不拦截按键（空格、方向键都属于输入）。
  static bool get _typing {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    return context.widget is EditableText || context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool get _hasMusic => legacyTruthy(playerState.musicInfo['id']);

  void _changeVolume(double delta) {
    final v = (legacyNumber(settingState.setting['player.volume']).toDouble() + delta).clamp(0.0, 1.0);
    final rounded = (v * 100).round() / 100;
    unawaited(setVolume(rounded));
    updateSetting({'player.volume': rounded});
  }

  /// 桌面快捷键：空格 播放/暂停；Ctrl+←/→ 上一首/下一首；Ctrl+↑/↓ 音量；Ctrl+F 搜索；
  /// Ctrl+1…4 切换侧边栏页面；Ctrl+L 打开歌词（播放详情）；Esc 返回上一页。
  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent || _typing || !mounted) return false;
    final key = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    if (key == LogicalKeyboardKey.mediaPlayPause) {
      if (_hasMusic) togglePlay();
      return true;
    }
    if (key == LogicalKeyboardKey.mediaTrackNext) {
      if (_hasMusic) unawaited(playNext());
      return true;
    }
    if (key == LogicalKeyboardKey.mediaTrackPrevious) {
      if (_hasMusic) unawaited(playPrev());
      return true;
    }
    // 播放详情等推入的页面在首页之上时，只响应媒体键与空格。
    final onHome = ModalRoute.of(context)?.isCurrent ?? true;
    if (key == LogicalKeyboardKey.escape && !onHome) {
      unawaited(navigatorKey.currentState?.maybePop());
      return true;
    }
    if (!ctrl) {
      if (key == LogicalKeyboardKey.space && !HardwareKeyboard.instance.isShiftPressed && !HardwareKeyboard.instance.isAltPressed) {
        if (_hasMusic) togglePlay();
        return _hasMusic;
      }
      return false;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (_hasMusic) unawaited(playNext());
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (_hasMusic) unawaited(playPrev());
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _changeVolume(0.05);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _changeVolume(-0.05);
      return true;
    }
    if (!onHome) return false;
    if (key == LogicalKeyboardKey.keyF) {
      setNavActiveId('nav_search');
      return true;
    }
    if (key == LogicalKeyboardKey.keyL) {
      if (_hasMusic) {
        requestPlayDetailLyricPage();
        pushPlayDetailScreen(commonState.componentIds['home']);
      }
      return true;
    }
    const digits = [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4];
    final index = digits.indexOf(key);
    if (index >= 0 && index < navMenus.length) {
      setNavActiveId(navMenus[index].id);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(_gap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const DesktopSidebar(),
            const SizedBox(width: _gap),
            Expanded(
              child: ValueListenableBuilder<Widget?>(
                valueListenable: homeBottomToolbar,
                builder: (context, toolbar, _) => Stack(children: [
                  Positioned.fill(
                    child: ChromeInset(
                      bottom: toolbar == null ? 0 : HomeChromeMetrics.nav + _gap * 2,
                      child: const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        HomeHeader(),
                        Expanded(child: Main()),
                      ]),
                    ),
                  ),
                  if (toolbar != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: _gap,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: GlassLayer(tintAmount: 0.62, child: toolbar),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(height: _gap),
        const DesktopPlayerBar(),
      ]),
    );
  }
}
