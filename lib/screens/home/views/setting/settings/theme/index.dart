import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../lang/i18n.dart';
import 'is_dynamic_bg.dart';
import 'is_font_shadow.dart';
import 'is_hide_bg_dark.dart';
import 'theme.dart';

/// 外观 › 主题：主题选择、显示选项与外观模式。
class Theme extends StatelessWidget {
  const Theme({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 外观默认跟随系统：最常用的「浅色 / 深色各用哪套主题」放在最前，
        // 强制浅色 / 深色的覆盖开关收进页面底部的「高级」
        const ThemePicker(),
        IosSection(
          header: context.t('appearance_display'),
          children: const [
            IosRowDivided(children: [IsHideBgDark(), IsDynamicBg(), IsFontShadow()]),
          ],
        ),
        const AppearanceMode(),
      ],
    );
  }
}
