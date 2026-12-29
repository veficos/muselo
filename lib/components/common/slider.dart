import 'package:flutter/material.dart';

import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../../theme/tokens/tokens.dart';

/// iOS UISlider 风格的滑块。[step] 大于 0 时按步长分段；值会被夹在 [minimumValue]..[maximumValue] 内。
class MuseloSlider extends StatelessWidget {
  final double value;
  final double minimumValue;
  final double maximumValue;
  final double? step;
  final ValueChanged<double>? onSlidingStart;
  final ValueChanged<double>? onSlidingComplete;
  final ValueChanged<double>? onValueChange;
  const MuseloSlider({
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
  Widget build(BuildContext context) {
    final theme = context.theme;
    final divisions = step != null && step! > 0 ? ((maximumValue - minimumValue) / step!).round() : null;
    // iOS UISlider：4pt 圆角轨道（已走过部分用主色）、白色带阴影的圆形滑块，没有按压光晕。
    final thumb = scaleSizeW(13);
    return SizedBox(
      height: scaleSizeH(36),
      child: SliderTheme(
        data: SliderThemeData(
          activeTrackColor: theme.tokens.accentSolid,
          inactiveTrackColor: theme.tokens.controlTrack,
          thumbColor: const Color(0xFFFFFFFF),
          overlayColor: MuseloColors.transparent,
          trackHeight: scaleSizeH(4),
          thumbShape: RoundSliderThumbShape(enabledThumbRadius: thumb, disabledThumbRadius: thumb, elevation: 3, pressedElevation: 5),
          overlayShape: RoundSliderOverlayShape(overlayRadius: thumb + 1),
          showValueIndicator: ShowValueIndicator.never,
          tickMarkShape: SliderTickMarkShape.noTickMark,
          activeTickMarkColor: MuseloColors.transparent,
          inactiveTickMarkColor: MuseloColors.transparent,
          trackShape: const RoundedRectSliderTrackShape(),
        ),
        child: Slider(
          value: value.clamp(minimumValue, maximumValue).toDouble(),
          min: minimumValue,
          max: maximumValue,
          divisions: divisions,
          onChangeStart: onSlidingStart,
          onChangeEnd: onSlidingComplete,
          onChanged: (v) => onValueChange?.call(v < minimumValue ? minimumValue : v),
        ),
      ),
    );
  }
}
