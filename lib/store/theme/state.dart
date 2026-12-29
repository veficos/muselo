import '../../theme/initial_theme.dart';

/// 主题模块的全局状态。
class ThemeStoreState {
  bool shouldUseDarkColors = false;
  /// 当前激活主题（ActiveTheme 结构），初始为 [initialTheme] 的副本。
  Map<String, dynamic> theme = {...initialTheme};
}

final themeState = ThemeStoreState();
