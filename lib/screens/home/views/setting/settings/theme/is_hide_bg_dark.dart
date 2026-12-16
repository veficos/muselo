import 'package:flutter/widgets.dart';

import '../../../../../../core/common.dart';
import '../../../../../../core/theme.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../components/check_box_item.dart';

class IsHideBgDark extends StatelessWidget {
  const IsHideBgDark({super.key});

  void _setIsHideBgDark(bool isHideBgDark) {
    updateSetting({'theme.hideBgDark': isHideBgDark});
    refreshTheme();
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      settingKey: 'theme.hideBgDark',
      builder: (context, isHideBgDark) => CheckBoxItem(check: isHideBgDark, label: context.t('setting_basic_theme_hide_bg_dark'), onChange: _setIsHideBgDark),
    );
  }
}
