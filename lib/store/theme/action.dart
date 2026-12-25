import '../../event/state_event.dart';
import '../../theme/themes/index.dart';
import '../../theme/theme.dart';
import '../../theme/appearance.dart';
import '../../theme/typography.dart';
import 'state.dart';

/// 应用一份主题配置：生成激活色板、字体与外观，然后通知界面和 `themeUpdated` 事件。
void setTheme(Map<String, dynamic> theme) {
  themeState.theme = buildActiveThemeColors(theme);
  // 字体必须先于主题通知生效，界面重建时读到的字号与字体族才是新值。
  applyTypography(themeState.theme['typography']);
  applyAppearance(themeState.theme);
  activeThemeNotifier.value = MuseloTheme(themeState.theme);
  stateEvent.themeUpdated(themeState.theme);
}

void setShouldUseDarkColors(bool shouldUseDarkColors) {
  if (themeState.shouldUseDarkColors == shouldUseDarkColors) return;
  themeState.shouldUseDarkColors = shouldUseDarkColors;
}
