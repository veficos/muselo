import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../common/button.dart';
import '../common/dashed_border.dart';
import '../common/file_select.dart';
import '../common/image.dart';
import '../common/text.dart';
import '../../theme/tokens/tokens.dart';

/// 封面编辑项：封面预览，以及移除、在线匹配、从本地选择图片（jpg / jpeg / png）三个操作。
class MetadataPicItem extends StatefulWidget {
  final String value;
  final String label;
  final VoidCallback onOnlineMatch;
  final ValueChanged<String> onChanged;
  const MetadataPicItem({super.key, required this.value, required this.label, required this.onOnlineMatch, required this.onChanged});
  @override
  State<MetadataPicItem> createState() => _MetadataPicItemState();
}

class _MetadataPicItemState extends State<MetadataPicItem> {
  final _fileSelectKey = GlobalKey<MuseloFileSelectState>();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    Widget btn(String key, VoidCallback onPress) => MuseloTouchableOpacity(onPress: onPress, child: MuseloText(context.t(key), size: MuseloType.ptLabel, color: theme.tokens.accent));
    return Padding(
      padding: EdgeInsets.only(bottom: scaleSizeH(15)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Padding(padding: EdgeInsets.only(bottom: scaleSizeH(2)), child: MuseloText(widget.label, size: MuseloType.ptText)),
          Expanded(child: Padding(
            padding: EdgeInsetsDirectional.only(start: scaleSizeW(30)),
            child: Wrap(alignment: WrapAlignment.end, spacing: scaleSizeW(15), runSpacing: scaleSizeH(5), children: [
              btn('metadata_edit_modal_form_remove_pic', () => widget.onChanged('')),
              btn('metadata_edit_modal_form_match_pic', widget.onOnlineMatch),
              btn('metadata_edit_modal_form_select_pic', () {
                _fileSelectKey.currentState?.show(
                  ReadOptions(title: i18n.t('metadata_edit_modal_form_select_pic_title'), dirOnly: false, filter: const ['jpg', 'jpeg', 'png']),
                  widget.onChanged,
                );
              }),
            ]),
          )),
        ]),
        Padding(
          padding: EdgeInsets.only(top: scaleSizeH(5)),
          child: MuseloImage(
            url: widget.value,
            cache: false,
            width: scaleSizeW(180),
            height: scaleSizeH(180),
            border: Border.all(color: theme.tokens.border, width: 0.4),
            placeholderBorder: DashedBorder.all(color: theme.tokens.border, width: 0.4),
          ),
        ),
        MuseloFileSelect(key: _fileSelectKey),
      ]),
    );
  }
}
