import 'package:flutter/widgets.dart';

import '../../../../../core/common.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/setting/hook.dart';
import '../../../../../components/ios/ios_list.dart';
import 'check_box_item.dart';
import 'section.dart';

/// 布尔设置项的开关行：读写 [settingKey]，标题取 [labelKey] 的翻译。
/// [onChange] 缺省时直接 updateSetting；需要先调原生接口或换时机写入的设置项自行传入。
class SettingSwitch extends StatelessWidget {
  final String settingKey;
  final String labelKey;
  final String? helpDescKey;
  final void Function(bool value)? onChange;

  const SettingSwitch(
    this.settingKey,
    this.labelKey, {
    super.key,
    this.helpDescKey,
    this.onChange,
  });

  void _update(bool value) {
    if (onChange != null) {
      onChange!(value);
    } else {
      updateSetting({settingKey: value});
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      settingKey: settingKey,
      builder: (context, value) {
        final item = CheckBoxItem(check: value, label: context.t(labelKey), onChange: _update);
        // 说明文字放在分组下方（iOS「设置」的写法），而不是藏在「?」弹窗里
        if (helpDescKey != null) return IosSection(footer: context.t(helpDescKey!), children: [item]);
        return item;
      },
    );
  }
}

/// 带说明的开关：单独成组，说明作为组页脚显示在下方；放进 [Section] 时不并入相邻卡片。
class SettingFooterSwitch extends SettingSwitch with SettingSubSection {
  const SettingFooterSwitch(super.settingKey, super.labelKey, {super.key, required String super.helpDescKey, super.onChange});
}
