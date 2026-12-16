import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import 'button.dart';
import 'text.dart';
import '../../theme/tokens/tokens.dart';

class MuseloButtonPrimary extends StatelessWidget {
  /// 按钮文字（与 child 二选一）
  final String? text;
  final Widget? child;
  /// 文字字号（pt），默认跟随主题的 text 字号。
  final double? size;
  final bool disabled;
  final VoidCallback? onPress;
  const MuseloButtonPrimary({super.key, this.text, this.child, this.size, this.disabled = false, this.onPress});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MuseloButton(
      color: theme.tokens.accentContainer,
      padding: EdgeInsets.symmetric(horizontal: scaleSizeW(14), vertical: scaleSizeH(7)),
      borderRadius: BorderRadius.circular(999),
      margin: EdgeInsetsDirectional.only(end: scaleSizeW(10)),
      onPress: onPress,
      disabled: disabled,
      child: child ?? MuseloText(text ?? '', size: size ?? MuseloType.ptText, color: theme.tokens.accent, fontWeight: MuseloType.medium),
    );
  }
}
