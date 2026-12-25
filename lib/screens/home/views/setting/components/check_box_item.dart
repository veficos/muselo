import 'package:flutter/widgets.dart';

import '../../../../../components/common/check_box/index.dart';
import '../../../../../components/ios/ios_list.dart';

/// 设置页的勾选项，按参数呈现为三种行：
/// - [need] 为 true：单选打勾行；
/// - 只给 [child]：自定义内容的复选框行；
/// - 其他情况：带 [label] 的开关行。
class CheckBoxItem extends StatelessWidget {
  final bool check;
  final String? label;
  final Widget? child;
  final void Function(bool check) onChange;
  final bool disabled;

  /// 单选语义：为 true 时显示为打勾行，点击已选中项不会取消。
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
