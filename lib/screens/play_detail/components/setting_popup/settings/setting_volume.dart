import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../config/legacy_values.dart' show legacyNumber;
import '../../../../../core/common.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../plugins/player/index.dart' show setVolume;
import 'setting_slider.dart';

/// 音量滑块（0–100%，设置中存 0–1）。拖动中实时调整音量，松手后写入设置。
class SettingVolume extends StatelessWidget {
  const SettingVolume({super.key});

  @override
  Widget build(BuildContext context) => SettingSliderRow(
        settingKey: 'player.volume',
        title: context.t('play_detail_setting_volume'),
        toSliderValue: (v) => (legacyNumber(v) * 100).truncateToDouble(),
        formatLabel: (v) => '${v.truncate()}%',
        min: 0,
        max: 100,
        step: 1,
        minIcon: const Icon(CupertinoIcons.speaker_fill),
        maxIcon: const Icon(CupertinoIcons.speaker_3_fill),
        onValueChange: (value) {
          setVolume(value.truncate() / 100);
        },
        onSlidingComplete: (value, volume) {
          final v = value.truncate();
          if (volume == v) return;
          updateSetting({'player.volume': v / 100});
        },
      );
}
