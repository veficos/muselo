import 'package:flutter/widgets.dart';

import '../store/theme/state.dart';
import 'color_parser.dart';

class MuseloTheme {
  final Map<String, dynamic> raw;
  MuseloTheme(this.raw);

  bool get isDark => raw['isDark'] == true;

  /// 背景图：asset 路径（assets/...）/ 本地文件路径 / url；无则 null
  String? get bgImage => raw['bg-image'] as String?;

  Color color(String key) => parseColor(raw[key]?.toString());
  Color operator [](String key) => color(key);
}

final activeThemeNotifier = ValueNotifier<MuseloTheme>(MuseloTheme(themeState.theme));

class AppTheme extends InheritedWidget {
  final MuseloTheme theme;
  const AppTheme({super.key, required this.theme, required super.child});

  static MuseloTheme of(BuildContext context) {
    final w = context.dependOnInheritedWidgetOfExactType<AppTheme>();
    return w?.theme ?? activeThemeNotifier.value;
  }

  @override
  bool updateShouldNotify(AppTheme oldWidget) => oldWidget.theme != theme;
}

/// 主题提供者：监听 [activeThemeNotifier]，经 [AppTheme] 向子树提供当前主题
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

extension ThemeContext on BuildContext {
  MuseloTheme get theme => AppTheme.of(this);
}
