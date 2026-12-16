import 'package:flutter/widgets.dart';

import '../../../../../config/legacy_values.dart' show legacyNumberString;
import '../../../../../core/common.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'setting_slider.dart';

class SettingLrcFontSize extends StatelessWidget {
  /// 'horizontal' | 'vertical'
  final String direction;
  const SettingLrcFontSize({super.key, required this.direction});

  @override
  Widget build(BuildContext context) {
    final settingKey = direction == 'horizontal' ? 'playDetail.horizontal.style.lrcFontSize' : 'playDetail.vertical.style.lrcFontSize';
    // 两端的大小「A」与系统「显示与亮度 › 文字大小」一致。
    Widget a(double size) => Builder(
          builder: (context) => Text('A', style: TextStyle(fontSize: setSpText(size), fontWeight: FontWeight.w500, color: IconTheme.of(context).color, height: 1)),
        );
    return SettingSliderRow(
      key: ValueKey(settingKey),
      settingKey: settingKey,
      title: context.t('play_detail_setting_lrc_font_size'),
      toSliderValue: (v) => (v as num).toDouble(),
      formatLabel: legacyNumberString,
      min: 100,
      max: 300,
      step: 2,
      minIcon: a(12),
      maxIcon: a(20),
      onSlidingComplete: (value, lrcFontSize) {
        final v = value.round();
        if (lrcFontSize == v) return;
        updateSetting({settingKey: v});
      },
    );
  }
}
