import 'package:flutter/widgets.dart';

import '../../../../../config/legacy_values.dart' show legacyNumberString;
import '../../../../../core/common.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'setting_slider.dart';

/// 歌词字号滑块。设置值范围 100–300，歌词列表按「设置值 / 10」作为字号使用。
class SettingLrcFontSize extends StatelessWidget {
  /// 'horizontal' 或 'vertical'，选择横屏或竖屏各自的字号设置键。
  final String direction;
  const SettingLrcFontSize({super.key, required this.direction});

  @override
  Widget build(BuildContext context) {
    final settingKey = direction == 'horizontal' ? 'playDetail.horizontal.style.lrcFontSize' : 'playDetail.vertical.style.lrcFontSize';
    // 两端用一小一大的「A」，沿用 iOS「显示与亮度 › 文字大小」的样式。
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
