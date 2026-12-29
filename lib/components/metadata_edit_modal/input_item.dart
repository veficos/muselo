import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../utils/native_text.dart';
import '../common/input.dart';
import '../common/text.dart';
import '../../theme/tokens/tokens.dart';

/// 元数据表单中的单行输入项：上方标签、输入框，可选的错误说明。
class MetadataInputItem extends StatelessWidget {
  final String value;
  final String label;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboardType;

  /// 校验不通过时显示在输入框下方的红色说明（iOS 表单写法）；为 null 时不显示。
  final String? errorText;
  const MetadataInputItem({super.key, required this.value, required this.label, required this.onChanged, this.keyboardType, this.errorText});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: EdgeInsets.only(bottom: 15),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: EdgeInsets.only(bottom: 2), child: MuseloText(label, size: MuseloType.ptText)),
        MuseloInput(value: nativeText(value), onChangeText: onChanged, keyboardType: keyboardType, backgroundColor: theme.tokens.inputFill),
        if (errorText != null)
          Padding(padding: EdgeInsets.only(top: 4), child: MuseloText(errorText!, size: MuseloType.ptCaption, color: theme.tokens.destructiveText)),
      ]),
    );
  }
}
