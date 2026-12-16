import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import 'text.dart';

/// type: 'normal' | 'secondary' | 'tertiary'
class MuseloBadge extends StatelessWidget {
  final String text;
  final String type;
  const MuseloBadge(this.text, {super.key, this.type = 'normal'});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final c = theme.tokens;
    final color = switch (type) {
      'secondary' => c.badgeSecondary,
      'tertiary' => c.badgeTertiary,
      _ => c.badgePrimary,
    };
    return Padding(
      padding: EdgeInsetsDirectional.only(end: scaleSizeW(5)),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: color.withValues(alpha: theme.isDark ? 0.22 : 0.12),
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(4)))),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: scaleSizeW(4), vertical: scaleSizeH(0.5)),
          child: MuseloText(text, size: MuseloType.ptCaption2, color: color, fontWeight: MuseloType.semibold),
        ),
      ),
    );
  }
}
