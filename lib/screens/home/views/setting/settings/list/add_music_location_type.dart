import '../../../../../../components/ios/ios_list.dart';
import 'package:flutter/widgets.dart';

import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../components/check_box_item.dart';
import '../../components/section.dart';
import '../../components/sub_title.dart';

void _setAddMusicLocationType(String type) {
  updateSetting({'list.addMusicLocationType': type});
}

/// 列表设置 › 添加歌曲的位置：列表顶部或底部。
class AddMusicLocationType extends StatelessWidget with SettingSubSection {
  const AddMusicLocationType({super.key});

  @override
  Widget build(BuildContext context) {
    return SubTitle(title: context.t('setting_list_add_music_location_type'), children: [
      SettingValueBuilder<String?>(
        settingKey: 'list.addMusicLocationType',
        builder: (context, active) => IosRowDivided(children: [
          for (final (id, name) in const [('top', 'setting_list_add_music_location_type_top'), ('bottom', 'setting_list_add_music_location_type_bottom')])
            CheckBoxItem(
              key: ValueKey(id),
              check: active == id,
              label: context.t(name),
              onChange: (_) => _setAddMusicLocationType(id),
              need: true,
            ),
        ]),
      ),
    ]);
  }
}
