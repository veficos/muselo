import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../components/common/button.dart';
import '../../../components/common/text.dart';
import '../../../lang/i18n.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import 'jump_to_list.dart';

/// 播放详情页的歌名。满足 [canShowPlayingInList] 时可点按，尾部带「›」，点按执行 [showPlayingInList]；
/// 这是迷你播放器长按功能的可见入口。否则只显示文字。
class PlayingNameLink extends StatelessWidget {
  final String name;
  final double? size;
  final FontWeight? fontWeight;
  const PlayingNameLink({super.key, required this.name, this.size, this.fontWeight = FontWeight.w600});

  @override
  Widget build(BuildContext context) {
    final s = size;
    final text = s == null ? MuseloText(name, numberOfLines: 1, fontWeight: fontWeight) : MuseloText(name, numberOfLines: 1, size: s, fontWeight: fontWeight);
    if (!canShowPlayingInList()) return text;
    final tokens = context.theme.tokens;
    return Semantics(
      button: true,
      label: name,
      hint: context.t('player_show_in_list'),
      excludeSemantics: true,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.6,
        onPress: showPlayingInList,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: text),
          const SizedBox(width: 2),
          Icon(CupertinoIcons.chevron_right, size: (size ?? MuseloType.ptText) * 0.8, color: tokens.labelTertiary),
        ]),
      ),
    );
  }
}
