import '../../../../../../components/ios/ios_list.dart';
import 'package:flutter/widgets.dart';
import '../../../../../../utils/legacy_string.dart';

import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart' hide setLanguage;
import '../../../../../../store/setting/hook.dart';
import '../../components/check_box_item.dart';
import '../../components/section.dart';
import '../../components/sub_title.dart';

/// 基本设置 › 语言：单选列表。
class Language extends StatelessWidget with SettingSubSection {
  const Language({super.key});

  @override
  Widget build(BuildContext context) {
    return SubTitle(title: context.t('setting_basic_lang'), children: [
      SettingValueBuilder<dynamic>(
        settingKey: 'common.langId',
        builder: (context, activeLangId) => IosRowDivided(children: [
          for (final lang in langList)
            CheckBoxItem(
              key: ValueKey(lang.locale),
              check: legacyJsonEqual(activeLangId, lang.locale),
              label: lang.name,
              onChange: (_) => setLanguage(lang.locale),
              need: true,
            ),
        ]),
      ),
    ]);
  }
}
