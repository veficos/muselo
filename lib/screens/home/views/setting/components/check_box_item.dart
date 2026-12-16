import 'package:flutter/widgets.dart';

import '../../../../../components/common/check_box/index.dart';
import '../../../../../components/ios/ios_list.dart';

class CheckBoxItem extends StatelessWidget {
  final bool check;
  final String? label;
  final Widget? child;
  final void Function(bool check) onChange;
  final bool disabled;

  /// 单选语义。为 true 时点击已选中项不再取消。
  final bool need;
  final double size;

  const CheckBoxItem({
    super.key,
    required this.check,
    this.label,
    this.child,
    required this.onChange,
    this.disabled = false,
    this.need = false,
    this.size = 1,
  });

  @override
  Widget build(BuildContext context) {
    if (need) {
      return IosRow(
        title: label ?? '',
        content: label == null ? child : null,
        checked: check,
        disabled: disabled,
        onTap: check ? null : () => onChange(true),
      );
    }
    if (label == null && child != null) {
      return IosRowShell(
        child: MuseloCheckBox(
          check: check,
          onChange: onChange,
          disabled: disabled,
          need: need,
          size: size,
          child: child,
        ),
      );
    }
    return IosSwitchRow(
      title: label ?? '',
      value: check,
      disabled: disabled,
      onChanged: onChange,
    );
  }
}
