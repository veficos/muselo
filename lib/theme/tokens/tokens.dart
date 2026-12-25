import 'package:flutter/widgets.dart';

import '../theme.dart';
import 'buttons.dart';
import 'colors.dart';
import 'controls.dart';
import 'glass.dart';

export 'buttons.dart';
export 'colors.dart';
export 'controls.dart';
export 'glass.dart';
export 'metrics.dart';

// 主题设计令牌的统一入口：导出各 token 文件，并提供从 context / 主题取令牌的扩展。

/// 从 [BuildContext] 取主题令牌。
extension MuseloTokensContext on BuildContext {
  /// 当前主题的语义色；会让调用方订阅主题变化。
  MuseloColors get colors => MuseloColors.of(theme);
}

/// 从 [MuseloTheme] 取各类令牌（均按主题实例缓存）。
extension MuseloThemeTokens on MuseloTheme {
  /// 主题的语义色。
  MuseloColors get tokens => MuseloColors.of(this);

  /// 主题脚本声明的按钮样式。
  MuseloButtonStyle get buttons => MuseloButtonStyle.of(this);

  /// 主题脚本声明的玻璃材质。
  MuseloGlassStyle get glass => MuseloGlassStyle.of(this);

  /// 主题脚本声明的控件与播放器样式（筛选标签、顶栏按钮、进度条、歌词）。
  MuseloControlStyle get controls => MuseloControlStyle.of(this);
}
