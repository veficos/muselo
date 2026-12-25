import 'package:flutter/widgets.dart';

import '../../../components/common/icon.dart';
import '../../../components/glass/glass.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import 'icon_btn.dart';

/// 播放详情页的上一首 / 播放暂停 / 下一首按钮，横竖屏共用；[size] 为视觉直径。
class PlayDetailCtrlBtn extends StatelessWidget {
  final String icon;
  final double size;
  final VoidCallback onPress;

  /// 为 true 时画成带光晕的强调色实心圆（用于播放 / 暂停）。
  final bool primary;
  const PlayDetailCtrlBtn({super.key, required this.icon, required this.size, required this.onPress, this.primary = false});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final iconWidget = MuseloIcon(icon, color: primary ? theme.tokens.onAccent : MuseloGlass.foreground(theme), rawSize: primary ? size * 0.46 : size * 0.6);
    return PlayDetailIconHit(
      icon: icon,
      size: size,
      onPress: onPress,
      child: primary
          ? DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: theme.tokens.accentSolid,
                boxShadow: [BoxShadow(color: theme.tokens.accentGlow, blurRadius: 18, offset: const Offset(0, 6))],
              ),
              child: Center(child: iconWidget),
            )
          : Center(child: iconWidget),
    );
  }
}
