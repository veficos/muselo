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
const Y_LIST = ['top', 'center', 'bottom'];

/// 歌词竖直对齐：上 / 中 / 下（仅 Android 悬浮窗）。先通知原生，成功后再写入设置。
class TextPositionY extends StatelessWidget with SettingSubSection {
  const TextPositionY({super.key});

  void _setPosition(String id) {
    setDesktopLyricTextPosition(null, id).then((_) {
      updateSetting({'desktopLyric.textPosition.y': id});
    });
  }

  @override
  Widget build(BuildContext context) {
    return SubTitle(title: context.t('setting_lyric_desktop_text_y'), children: [
      SettingValueBuilder<String?>(
        settingKey: 'desktopLyric.textPosition.y',
        builder: (context, active) => IosRowDivided(children: [
          for (final id in Y_LIST)
            CheckBoxItem(
              key: ValueKey(id),
              check: active == id,
              label: context.t('setting_lyric_desktop_text_y_$id'),
              onChange: (_) => _setPosition(id),
              need: true,
            ),
        ]),
      ),
    ]);
  }
}
