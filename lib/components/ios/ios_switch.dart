import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import 'ios_theme.dart';
import '../../theme/tokens/tokens.dart';

/// iOS 原生开关尺寸 51×31pt；先按原尺寸布局，再用 FittedBox 整体缩放到屏幕比例。
const double _kSwitchWidth = 51;
const double _kSwitchHeight = 31;

/// iOS 风格开关：主色轨道，切换时给选择触感；[onChanged] 为 null 时禁用。
///
/// 内部 CupertinoSwitch 的语义被排除，改由外层以 [semanticLabel] + toggled 状态统一暴露。
class IosSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  const IosSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final sw = CupertinoSwitch(
      value: value,
      applyTheme: false,
      activeTrackColor: IosColors.tint(theme),
      inactiveTrackColor: theme.tokens.controlTrack,
      onChanged: onChanged == null
          ? null
          : (v) {
              IosHaptics.selection();
              onChanged!(v);
            },
    );
    return Semantics(
      label: semanticLabel,
      toggled: value,
      child: ExcludeSemantics(
        child: SizedBox(
          width: scaleSizeW(_kSwitchWidth),
          height: scaleSizeH(_kSwitchHeight),
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: _kSwitchWidth,
              height: _kSwitchHeight,
              child: sw,
            ),
          ),
        ),
      ),
    );
  }
}
