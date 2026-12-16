import '../../theme/initial_theme.dart';

class ThemeStoreState {
  bool shouldUseDarkColors = false;
  /// Muselo.ActiveTheme
  Map<String, dynamic> theme = {...initialTheme};
}

final themeState = ThemeStoreState();
