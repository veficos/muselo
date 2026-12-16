import 'package:flutter/widgets.dart';

import '../../components/common/status_bar.dart';
import '../../event/state_event.dart';
import '../../theme/themes/index.dart';
import '../../utils/tools.dart';
import '../theme.dart';

class _AppearanceObserver extends WidgetsBindingObserver {
  final void Function(String color) onChange;
  _AppearanceObserver(this.onChange);
  @override
  void didChangePlatformBrightness() => onChange(getAppearance());
}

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
