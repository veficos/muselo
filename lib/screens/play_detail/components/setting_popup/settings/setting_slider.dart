import 'package:flutter/widgets.dart';

import '../../../../../components/common/slider.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../event/state_event.dart';
import '../../../../../store/setting/state.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';

/// 绑定某个设置键的滑块行：上方标题与当前值（可附带操作，如「重置」），下方两端带图标的滑块。
///
/// 拖动中显示滑块值，否则显示设置值；设置在别处被修改时（configUpdated 事件）自动同步，拖动中不打断。
/// 写入设置由调用方在 [onSlidingComplete] 中完成。
class SettingSliderRow extends StatefulWidget {
  final String settingKey;
  final String title;

  /// 把设置中存储的值换算为滑块值。
  final double Function(dynamic settingValue) toSliderValue;
  final String Function(double value) formatLabel;
  final double min;
  final double max;
  final double step;

  /// 滑块最小值一侧与最大值一侧的图标。
  final Widget minIcon;
  final Widget maxIcon;

  /// 标题行中位于数值左侧的附加操作；参数为当前显示的值。
  final Widget Function(double value)? accessory;
  /// 拖动过程中每次值变化时调用，用于实时预览（如音量）。
  final void Function(double value)? onValueChange;

  /// 松手时调用，参数为最终滑块值与当前设置对应的滑块值，调用方据此决定是否写入设置。
  final void Function(double value, double settingSliderValue) onSlidingComplete;
  const SettingSliderRow({
    super.key,
    required this.settingKey,
    required this.title,
    required this.toSliderValue,
    required this.formatLabel,
    required this.min,
    required this.max,
    required this.step,
    required this.minIcon,
    required this.maxIcon,
    this.accessory,
    this.onValueChange,
    required this.onSlidingComplete,
  });
  @override
  State<SettingSliderRow> createState() => SettingSliderRowState();
}

class SettingSliderRowState extends State<SettingSliderRow> {
  late double settingValue = widget.toSliderValue(settingState.setting[widget.settingKey]);
  late double sliderValue = settingValue;
  bool isSliding = false;

  void _handleConfigUpdate(List<String> keys, Map<String, dynamic> _) {
    if (!keys.contains(widget.settingKey) || !mounted) return;
    setState(() {
      settingValue = widget.toSliderValue(settingState.setting[widget.settingKey]);
      if (!isSliding) sliderValue = settingValue;
    });
  }

  /// 由外部直接设置滑块位置，例如「重置」。
  void setSliderValue(double value) {
    if (mounted) setState(() => sliderValue = value);
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('configUpdated', _handleConfigUpdate);
  }

  @override
  void dispose() {
    stateEvent.off('configUpdated', _handleConfigUpdate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final shown = isSliding ? sliderValue : settingValue;
    return IosRowShell(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.rowInset, scaleSizeH(11), IosMetrics.rowInset, scaleSizeH(6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: MuseloText(widget.title, size: IosType.ptBody, color: IosColors.label(theme), numberOfLines: 1)),
          if (widget.accessory != null) widget.accessory!(shown),
          // 拖动时数值逐帧变化，必须用 Flutter 的 Text：原生文本视图异步测量宽度，内容变化时会被截断。
          SizedBox(
            width: scaleSizeW(56),
            child: Text(
              widget.formatLabel(shown),
              maxLines: 1,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: setSpText(IosType.ptBody),
                color: IosColors.secondaryLabel(theme),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ]),
        Row(children: [
          IconTheme(data: IconThemeData(color: IosColors.secondaryLabel(theme), size: scaleSizeW(16)), child: widget.minIcon),
          Expanded(
            child: MuseloSlider(
              value: sliderValue,
              minimumValue: widget.min,
              maximumValue: widget.max,
              step: widget.step,
              onSlidingStart: (_) => setState(() => isSliding = true),
              onValueChange: (value) {
                setState(() => sliderValue = value);
                widget.onValueChange?.call(value);
              },
              onSlidingComplete: (value) {
                setState(() {
                  isSliding = false;
                  sliderValue = value;
                });
                widget.onSlidingComplete(value, settingValue);
              },
            ),
          ),
          IconTheme(data: IconThemeData(color: IosColors.secondaryLabel(theme), size: scaleSizeW(22)), child: widget.maxIcon),
        ]),
      ]),
    );
  }
}
