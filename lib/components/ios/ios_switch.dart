import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import 'ios_theme.dart';
import '../../theme/tokens/tokens.dart';

/// iOS 原生开关的尺寸是 51x31。
const double _kSwitchWidth = 51;
const double _kSwitchHeight = 31;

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
