import '../../../../../../components/ios/ios_list.dart';
import 'package:flutter/widgets.dart';
import '../../../../../../utils/legacy_string.dart';

import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../components/check_box_item.dart';
import '../../components/section.dart';
import '../../components/sub_title.dart';

const _list = [
  ('file', 'setting_basic_share_type_file'),
  ('system', 'setting_basic_share_type_system'),
  ('clipboard', 'setting_basic_share_type_clipboard'),
];

/// 每种分享方式对应的页脚说明，随选中项切换；未知值按「发送文件」说明。
const _footer = {
  'file': 'setting_basic_share_type_file_tip',
  'system': 'setting_basic_share_type_system_tip',
  'clipboard': 'setting_basic_share_type_clipboard_tip',
};

void _setShareType(String type) {
  updateSetting({'common.shareType': type});
}

/// 基本设置 › 分享方式：发送文件 / 系统分享 / 复制到剪贴板，页脚说明随选中项变化。
class ShareType extends StatelessWidget with SettingSubSection {
  const ShareType({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<dynamic>(
      settingKey: 'common.shareType',
      builder: (context, active) {
        final key = _footer[active?.toString()] ?? 'setting_basic_share_type_file_tip';
        return SubTitle(title: context.t('setting_basic_share_type'), footer: context.t(key), children: [
          IosRowDivided(children: [
            for (final (id, name) in _list)
              CheckBoxItem(
                key: ValueKey(id),
                check: legacyJsonEqual(active, id),
                label: context.t(name),
                onChange: (_) => _setShareType(id),
                need: true,
              ),
          ]),
        ]);
      },
    );
  }
}
