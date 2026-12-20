import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../config/legacy_values.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/legacy_error.dart';
import '../glass/glass.dart' show GlassPillButton;
import '../common/text.dart';
import '../../theme/tokens/tokens.dart';

List<String> _parsePath(String? fileName) {
  if (fileName == null) {
    throw const LegacyError("Cannot read property 'substring' of null", name: 'TypeError');
  }
  final idx = fileName.lastIndexOf('.');
  final base = idx < 0 ? '' : fileName.substring(0, idx);
  return base.split('-').map(legacyTrim).toList();
}

class MetadataParseName extends StatelessWidget {
  final String? fileName;
  final ValueChanged<String> onNameChanged;
  final ValueChanged<String> onSingerChanged;
  const MetadataParseName({super.key, required this.fileName, required this.onNameChanged, required this.onSingerChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 15),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: EdgeInsets.only(bottom: 2), child: MuseloText(context.t('metadata_edit_modal_form_parse_name'), size: MuseloType.ptText)),
        Padding(
          padding: EdgeInsets.only(top: 5),
          // 两个次要操作：主色着色的玻璃胶囊（bordered 角色），间距由 Wrap 统一给，不靠按钮自带外边距。
          child: Wrap(spacing: scaleSizeW(10), runSpacing: scaleSizeH(5), children: [
            GlassPillButton(
              context.t('metadata_edit_modal_form_parse_name_singer'),
              primary: true,
              height: MuseloSize.ptCompactButton,
              padding: EdgeInsets.symmetric(horizontal: scaleSizeW(14)),
              onPress: () {
                final p = _parsePath(fileName);
                onNameChanged(p[0]);
                if (p.length > 1 && p[1].isNotEmpty) onSingerChanged(p[1]);
              },
            ),
            GlassPillButton(
              context.t('metadata_edit_modal_form_parse_singer_name'),
              primary: true,
              height: MuseloSize.ptCompactButton,
              padding: EdgeInsets.symmetric(horizontal: scaleSizeW(14)),
              onPress: () {
                final p = _parsePath(fileName);
                onSingerChanged(p[0]);
                if (p.length > 1 && p[1].isNotEmpty) onNameChanged(p[1]);
              },
            ),
          ]),
        ),
      ]),
    );
  }
}
