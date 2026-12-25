import '../../../../../../components/ios/ios_list.dart';
import 'package:flutter/widgets.dart';

import '../../../../../../core/common.dart';
import '../../../../../../core/desktop_lyric.dart' show setDesktopLyricTextPosition;
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../components/check_box_item.dart';
import '../../components/section.dart';
import '../../components/sub_title.dart';

// ignore: constant_identifier_names
const X_LIST = ['left', 'center', 'right'];

/// 歌词水平对齐：左 / 中 / 右。先通知原生，成功后再写入设置。
class TextPositionX extends StatelessWidget with SettingSubSection {
  const TextPositionX({super.key});

  void _setPosition(String id) {
    setDesktopLyricTextPosition(id, null).then((_) {
      updateSetting({'desktopLyric.textPosition.x': id});
    });
  }

  @override
  Widget build(BuildContext context) {
    return SubTitle(title: context.t('setting_lyric_desktop_text_x'), children: [
      SettingValueBuilder<String?>(
        settingKey: 'desktopLyric.textPosition.x',
        builder: (context, active) => IosRowDivided(children: [
          for (final id in X_LIST)
            CheckBoxItem(
              key: ValueKey(id),
              check: active == id,
              label: context.t('setting_lyric_desktop_text_x_$id'),
              onChange: (_) => _setPosition(id),
              need: true,
            ),
        ]),
      ),
    ]);
  }
}
