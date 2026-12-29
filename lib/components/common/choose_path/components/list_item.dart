import 'package:flutter/widgets.dart';

import '../../../../theme/theme.dart';
import '../../../../utils/common.dart' show dateFormat;
import '../../../../utils/pixel_ratio.dart';
import '../../button.dart';
import '../../icon.dart';
import '../../text.dart';
import '../../../../theme/tokens/tokens.dart';

/// 路径选择器里的一项（文件或目录）。[desc] 在没有 [mtime] 时作为副标题显示；[disabled] 项置灰不可点。
class PathItem {
  final String name;
  final String path;
  final bool isDir;
  final DateTime? mtime;
  final String? desc;
  final String? sizeText;
  final bool disabled;
  const PathItem({required this.name, required this.path, required this.isDir, this.mtime, this.desc, this.sizeText, this.disabled = false});
}

/// 路径选择器的一行：名称 + 修改时间（或描述），目录显示右箭头，文件显示大小。
class ChoosePathListItem extends StatelessWidget {
  final PathItem item;
  final void Function(PathItem item) onPress;

  /// 行宽占父级宽度的比例，取值 0..1。
  final double rowWidth;
  const ChoosePathListItem({super.key, required this.item, required this.onPress, this.rowWidth = 1});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final descText = item.mtime != null ? dateFormat(item.mtime!) : (item.desc ?? '');
    final info = Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: scaleSizeH(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MuseloText(item.name),
          Padding(padding: EdgeInsets.only(top: scaleSizeH(2)), child: MuseloText(descText, size: MuseloType.ptCaption, color: theme.tokens.labelSecondary, numberOfLines: 1)),
        ]),
      ),
    );
    final sizeText = Padding(
      padding: EdgeInsets.only(bottom: scaleSizeH(10)),
      child: MuseloText(item.sizeText ?? '', size: MuseloType.ptCaption, color: theme.tokens.labelSecondary),
    );
    final bottomSize = Column(mainAxisAlignment: MainAxisAlignment.end, children: [sizeText]);
    final row = Padding(
      padding: EdgeInsets.symmetric(horizontal: scaleSizeW(10)),
      child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        info,
        if (item.disabled)
          if (item.isDir) const SizedBox.shrink() else bottomSize
        else if (item.isDir)
          MuseloIcon('chevron-right', color: theme.tokens.labelTertiary, size: 18)
        else
          bottomSize,
      ])),
    );
    return FractionallySizedBox(
      widthFactor: rowWidth,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: scaleSizeW(10)),
        child: item.disabled ? Opacity(opacity: 0.3, child: row) : MuseloTouchableOpacity(onPress: () => onPress(item), child: row),
      ),
    );
  }
}
