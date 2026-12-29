import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/native_text.dart';
import '../common/text.dart';
import '../ios/ios_theme.dart';

/// 添加弹层顶部的单行说明（歌曲名 · 歌手，或已选数量）。
class MusicAddTitle extends StatelessWidget {
  final String text;
  const MusicAddTitle({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: IosMetrics.groupInset + MuseloSpace.xs, end: IosMetrics.groupInset, bottom: MuseloSpace.sm),
      child: MuseloText(nativeText(text), numberOfLines: 1, size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
    );
  }
}
