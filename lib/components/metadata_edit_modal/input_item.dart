import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../utils/native_text.dart';
import '../common/input.dart';
import '../common/text.dart';
import '../../theme/tokens/tokens.dart';

class MetadataInputItem extends StatelessWidget {
  final String value;
  final String label;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboardType;
  const MetadataInputItem({super.key, required this.value, required this.label, required this.onChanged, this.keyboardType});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: EdgeInsets.only(bottom: 15),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: EdgeInsets.only(bottom: 2), child: MuseloText(label, size: MuseloType.ptText)),
        MuseloInput(value: nativeText(value), onChangeText: onChanged, keyboardType: keyboardType, backgroundColor: theme.tokens.inputFill),
      ]),
    );
  }
}
