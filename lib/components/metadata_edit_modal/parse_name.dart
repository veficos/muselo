import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../config/legacy_values.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/legacy_error.dart';
import '../glass/glass.dart' show GlassPillButton;
import '../common/text.dart';
import '../../theme/tokens/tokens.dart';

/// 去掉扩展名后按 `-` 拆分文件名，各段去除首尾空白。
///
/// [fileName] 为 null 时抛出与旧 JS 实现一致的 TypeError；没有扩展名时返回 `['']`。
List<String> _parsePath(String? fileName) {
  if (fileName == null) {
    throw const LegacyError("Cannot read property 'substring' of null", name: 'TypeError');
  }
  final idx = fileName.lastIndexOf('.');
  final base = idx < 0 ? '' : fileName.substring(0, idx);
  return base.split('-').map(legacyTrim).toList();
}

/// 「从文件名解析」操作行：两个按钮分别按「歌名 - 歌手」或「歌手 - 歌名」拆分文件名并回填表单。
/// 第二段为空时只回填第一段。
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
          // 两个次要操作：主色着色的玻璃胶囊（bordered 角色）；间距统一由 Wrap 提供，不依赖按钮自带外边距。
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
