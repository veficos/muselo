import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_list.dart';

/// 设置页里的操作：iOS 分组列表中的纯文字操作行（主色文字；破坏性操作为红色），不带图标块。
/// [value] 是行尾的次级文字（例如可清理的条目数）。
class Button extends StatelessWidget {
  final String text;
  final VoidCallback? onPress;
  final bool disabled;

  /// 破坏性操作（删除、清空）用红色。
  final bool destructive;
  final String? value;
  const Button(
    this.text, {
    super.key,
    this.onPress,
    this.disabled = false,
    this.destructive = false,
    this.value,
  });

  @override
  Widget build(BuildContext context) => IosRow(
        title: text,
        value: value,
        tinted: !destructive,
        destructive: destructive,
        disabled: disabled || onPress == null,
        onTap: onPress,
      );
}
