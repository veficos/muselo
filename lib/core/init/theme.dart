import 'package:flutter/widgets.dart';

import '../../components/common/status_bar.dart';
import '../../event/state_event.dart';
import '../../theme/themes/index.dart';
import '../../utils/tools.dart';
import '../theme.dart';

/// 监听系统深浅色切换。
class _AppearanceObserver extends WidgetsBindingObserver {
  final void Function(String color) onChange;
  _AppearanceObserver(this.onChange);
  @override
  void didChangePlatformBrightness() => onChange(getAppearance());
}

/// 初始化主题：同步系统深浅色并在外观模式为「自动」时跟随系统切换，应用当前主题，
/// 并在主题变化时更新状态栏文字颜色（深色主题用浅色文字）。
Future<void> initTheme(Map<String, dynamic> setting) async {
  if (getIsSupportedAutoTheme()) {
    setShouldUseDarkColors(getAppearance() == 'dark');
    WidgetsBinding.instance.addObserver(
      _AppearanceObserver((color) {
        setShouldUseDarkColors(color == 'dark');
        if (appearanceMode() == 'auto') refreshTheme();
      }),
    );
  }

  ensureAppearanceMode();
  await refreshTheme();

  stateEvent.on('themeUpdated', (dynamic theme) {
    MuseloStatusBar.setBarStyle(
      (theme as Map)['isDark'] == true ? 'light-content' : 'dark-content',
    );
  });
}
