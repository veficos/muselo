import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../common/button.dart';
import '../common/input.dart';
import '../common/text.dart';
import '../../theme/tokens/tokens.dart';

/// 多行文本项，用于歌词编辑与文件名展示。
///
/// 提供 [onChanged] 时可编辑，并显示「移除」「在线匹配」操作；为 null 时作为展示用，改动不会回传给外部。
class MetadataTextAreaItem extends StatelessWidget {
  final String? value;
  final String label;
  final VoidCallback? onOnlineMatch;
  final ValueChanged<String>? onChanged;
  final int numberOfLines;
  final double? height;
  final Color? color;
  const MetadataTextAreaItem({super.key, required this.value, required this.label, this.onOnlineMatch, this.onChanged, this.numberOfLines = 2, this.height, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: EdgeInsets.only(bottom: scaleSizeH(15)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Padding(padding: EdgeInsets.only(bottom: scaleSizeH(2)), child: MuseloText(label, size: MuseloType.ptText)),
          if (onChanged != null)
            Expanded(child: Padding(
              padding: EdgeInsetsDirectional.only(start: scaleSizeW(30)),
              child: Wrap(alignment: WrapAlignment.end, spacing: scaleSizeW(15), runSpacing: scaleSizeH(5), children: [
                MuseloTouchableOpacity(onPress: () => onChanged!(''), child: MuseloText(context.t('metadata_edit_modal_form_remove_lyric'), size: MuseloType.ptLabel, color: theme.tokens.accent)),
                MuseloTouchableOpacity(onPress: onOnlineMatch, child: MuseloText(context.t('metadata_edit_modal_form_match_lyric'), size: MuseloType.ptLabel, color: theme.tokens.accent)),
              ]),
            )),
        ]),
        StatefulBuilder(builder: (context, rebuild) => MuseloInput(
          value: value,
          onChangeText: onChanged ?? (_) => rebuild(() {}),
          multiline: true,
          numberOfLines: numberOfLines,
          height: height,
          color: color,
          backgroundColor: theme.tokens.inputFill,
        )),
      ]),
    );
  }
}
