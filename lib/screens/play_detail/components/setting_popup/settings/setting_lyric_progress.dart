import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_list.dart';
import '../../../../../core/common.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/setting/hook.dart';

/// 开关：拖动歌词时是否显示定位线以便跳转播放进度。
class SettingLyricProgress extends StatelessWidget {
  const SettingLyricProgress({super.key});

  @override
  Widget build(BuildContext context) => SettingValueBuilder<bool>(
        settingKey: 'playDetail.isShowLyricProgressSetting',
        builder: (context, enabled) => IosSwitchRow(
          title: context.t('play_detail_setting_show_lyric_progress_setting'),
          value: enabled,
          onChanged: (check) => updateSetting({'playDetail.isShowLyricProgressSetting': check}),
        ),
      );
}
