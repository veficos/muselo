import 'package:flutter/widgets.dart';

import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../utils/legacy_string.dart' show legacyString;
import '../../components/slider.dart';

/// 桌面歌词的数值设置滑块：拖动时显示实时值，松手后先调 [apply] 通知原生，成功后再写入 [settingKey]。
class DesktopLyricSlider extends StatefulWidget {
  final String settingKey;
  final String titleKey;
  final double min;
  final double max;
  final double step;
  final Future<void> Function(num value) apply;

  const DesktopLyricSlider({
    super.key,
    required this.settingKey,
    required this.titleKey,
    required this.min,
    required this.max,
    required this.step,
    required this.apply,
  });

  @override
  State<DesktopLyricSlider> createState() => _DesktopLyricSliderState();
}

class _DesktopLyricSliderState extends State<DesktopLyricSlider> {
  num? _sliderSize;
  bool _isSliding = false;

  void _handleSlidingStart(double _) {
    setState(() => _isSliding = true);
  }

  void _handleValueChange(double value) {
    setState(() => _sliderSize = value.round());
  }

  // 值没变就不提交；原生调用完成后才写入设置，并结束拖动态。
  void _handleSlidingComplete(num? current, double v) {
    final value = v.round();
    if (current == value) {
      return;
    }
    widget
        .apply(value)
        .then((_) {
          updateSetting({widget.settingKey: value});
        })
        .whenComplete(() {
          if (mounted) setState(() => _isSliding = false);
        });
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<num?>(
      settingKey: widget.settingKey,
      builder: (context, current) => SettingSliderItem(
        title: context.t(widget.titleKey),
        value: legacyString((_isSliding ? (_sliderSize ?? current) : current) ?? ''),
        slider: Slider(
            minimumValue: widget.min,
            maximumValue: widget.max,
            onSlidingComplete: (v) => _handleSlidingComplete(current, v),
            onValueChange: _handleValueChange,
            onSlidingStart: _handleSlidingStart,
            step: widget.step,
            value: _isSliding
                ? (_sliderSize ?? current ?? 0).toDouble()
                : (current ?? 0).toDouble(),
          ),
      ),
    );
  }
}
