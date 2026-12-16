import '../../event/state_event.dart';
import '../../theme/themes/index.dart';
import '../../theme/theme.dart';
import '../../theme/appearance.dart';
import '../../theme/typography.dart';
import 'state.dart';

void setTheme(Map<String, dynamic> theme) {
  themeState.theme = buildActiveThemeColors(theme);
  // 字体设置先于主题通知生效，重建时读取到的字号与字体族已是新值。
  applyTypography(themeState.theme['typography']);
  applyAppearance(themeState.theme);
  activeThemeNotifier.value = MuseloTheme(themeState.theme);
  stateEvent.themeUpdated(themeState.theme);
}

void setShouldUseDarkColors(bool shouldUseDarkColors) {
  if (themeState.shouldUseDarkColors == shouldUseDarkColors) return;
  themeState.shouldUseDarkColors = shouldUseDarkColors;
}
