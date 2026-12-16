import 'package:flutter/widgets.dart';

import '../../../lang/i18n.dart';
import '../../../theme/theme.dart';
import '../../../utils/pixel_ratio.dart';
import '../../../utils/tools.dart';
import '../button.dart';
import '../icon.dart';
import '../text.dart';
import 'checkbox.dart';
import '../../../theme/tokens/tokens.dart';

class MuseloCheckBox extends StatelessWidget {
  final bool check;
  final String? label;

  /// 自定义 label 内容（label 为空时使用）
  final Widget? child;
  final void Function(bool check) onChange;
  final bool disabled;

  /// need=true 时：已勾选状态不允许取消（单选组用）
  final bool need;
  final double size;
  final double marginRight;
  final double marginBottom;
  final String? helpTitle;
  final String? helpDesc;

  const MuseloCheckBox({
    super.key,
    required this.check,
    this.label,
    this.child,
    required this.onChange,
    this.disabled = false,
    this.need = false,
    this.size = 1,
    this.marginRight = 0,
    this.marginBottom = 0,
    this.helpTitle,
    this.helpDesc,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isDisabled = need && check;
    void handleLabelPress() {
      if (isDisabled) return;
      onChange(!check);
    }

    Widget? help;
    if ((helpTitle ?? helpDesc ?? '').isNotEmpty) {
      help = MuseloTouchableOpacity(
        padding: EdgeInsets.symmetric(
          horizontal: scaleSizeW(8),
          vertical: scaleSizeH(3),
        ),
        onPress: () => tipDialog(
          title: helpTitle ?? '',
          message: helpDesc ?? '',
          btnText: i18n.t('understand'),
        ),
        child: MuseloIcon('help', size: 15 * size),
      );
    }

    final labelPadding = EdgeInsetsDirectional.only(
      end: scaleSizeW(3) + scaleSizeW(marginRight),
    );
    Widget labelContent(Color? color) => label != null && label!.isNotEmpty
        ? Padding(
            padding: EdgeInsets.only(top: scaleSizeH(2)),
            child: MuseloText(label!, size: 15 * size, color: color),
          )
        : (child ?? const SizedBox.shrink());

    final List<Widget> children;
    if (disabled) {
      children = [
        MuseloCheckboxIcon(
          status: check ? 'checked' : 'unchecked',
          disabled: true,
          size: size,
          tintColorTrue: theme.tokens.accentSolid.withValues(alpha: 0.5),
          tintColorFalse: theme.tokens.labelDisabled,
        ),
        Flexible(
          child: Padding(
            padding: labelPadding,
            child: labelContent(theme.tokens.labelTertiary),
          ),
        ),
        ?help,
      ];
    } else {
      children = [
        MuseloCheckboxIcon(
          status: check ? 'checked' : 'unchecked',
          disabled: isDisabled,
          onPress: handleLabelPress,
          size: size,
          tintColorTrue: theme.tokens.accentSolid,
          tintColorFalse: theme.tokens.labelTertiary,
        ),
        Flexible(
          child: MuseloTouchableOpacity(
            activeOpacity: 0.3,
            onPress: handleLabelPress,
            padding: labelPadding,
            child: labelContent(null),
          ),
        ),
        ?help,
      ];
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(
        end: scaleSizeW(15),
        bottom: scaleSizeH(marginBottom),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: children,
      ),
    );
  }
}
