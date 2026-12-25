import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_list.dart';

/// 设置页中的操作行：iOS 分组列表里的纯文字操作（主色文字，破坏性操作为红色），不带图标块。
/// [value] 为行尾的次级文字（例如可清理的条目数）；没有 [onPress] 时显示为禁用。
class Button extends StatelessWidget {
  final String text;
  final VoidCallback? onPress;
  final bool disabled;

  /// 破坏性操作（删除、清空）显示为红色。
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
