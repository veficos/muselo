import 'package:flutter/widgets.dart';

import '../store/theme/state.dart';
import 'color_parser.dart';

/// 对扁平主题表的只读包装：按键取颜色（CSS 颜色字符串即时解析）。
class MuseloTheme {
  final Map<String, dynamic> raw;
  MuseloTheme(this.raw);

  bool get isDark => raw['isDark'] == true;

  /// 背景图：asset 路径（assets/...）、本地文件路径或 url；没有背景图时为 null。
  String? get bgImage => raw['bg-image'] as String?;

  /// 取 [key] 对应的颜色；键不存在或无法解析时为透明色。
  Color color(String key) => parseColor(raw[key]?.toString());
  Color operator [](String key) => color(key);
}

/// 当前激活主题；setTheme 会替换它，[ThemeProvider] 据此重建子树。
final activeThemeNotifier = ValueNotifier<MuseloTheme>(MuseloTheme(themeState.theme));

/// 向子树提供当前主题的 InheritedWidget。
class AppTheme extends InheritedWidget {
  final MuseloTheme theme;
  const AppTheme({super.key, required this.theme, required super.child});

  /// 取最近的 [AppTheme] 主题并建立依赖；树中没有时退回 [activeThemeNotifier] 的当前值。
  static MuseloTheme of(BuildContext context) {
    final w = context.dependOnInheritedWidgetOfExactType<AppTheme>();
    return w?.theme ?? activeThemeNotifier.value;
  }

  @override
  bool updateShouldNotify(AppTheme oldWidget) => oldWidget.theme != theme;
}

/// 监听 [activeThemeNotifier]，经 [AppTheme] 向子树提供当前主题。
class ThemeProvider extends StatelessWidget {
  final Widget child;
  const ThemeProvider({super.key, required this.child});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<MuseloTheme>(
        valueListenable: activeThemeNotifier,
        builder: (context, theme, child) => AppTheme(theme: theme, child: child!),
        child: child,
      );
}

/// `context.theme` 简写，等同 [AppTheme.of]。
extension ThemeContext on BuildContext {
  MuseloTheme get theme => AppTheme.of(this);
}
