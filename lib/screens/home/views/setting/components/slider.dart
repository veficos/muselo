import '../../../../../components/common/slider.dart';
import 'package:flutter/widgets.dart';

import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';

/// 设置页滑块，外观与全局 [MuseloSlider] 一致。
class Slider extends StatelessWidget {
  final double value;
  final double minimumValue;
  final double maximumValue;
  final double? step;
  final ValueChanged<double>? onSlidingStart;
  final ValueChanged<double>? onSlidingComplete;
  final ValueChanged<double>? onValueChange;
  const Slider({
    super.key,
    required this.value,
    this.minimumValue = 0,
    this.maximumValue = 1,
    this.step,
    this.onSlidingStart,
    this.onSlidingComplete,
    this.onValueChange,
  });

  @override
  Widget build(BuildContext context) => MuseloSlider(
        value: value,
        minimumValue: minimumValue,
        maximumValue: maximumValue,
        step: step,
        onSlidingStart: onSlidingStart,
        onSlidingComplete: onSlidingComplete,
        onValueChange: onValueChange,
      );
}

/// 卡片中的滑块行：标题与当前值同一行（值靠右、次级文字色），滑块在下方撑满。
class SettingSliderItem extends StatelessWidget {
  final String title;
  final String value;
  final Widget slider;
  const SettingSliderItem({super.key, required this.title, required this.value, required this.slider});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return IosRowShell(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.rowInset, scaleSizeH(11), IosMetrics.rowInset, scaleSizeH(4)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: MuseloText(title, size: IosType.ptBody, color: IosColors.label(theme))),
          SizedBox(width: scaleSizeW(8)),
          MuseloText(value, size: IosType.ptBody, color: IosColors.secondaryLabel(theme), numberOfLines: 1),
        ]),
        slider,
      ]),
    );
  }
}
