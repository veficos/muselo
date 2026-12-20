import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/source_name.dart';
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

/// 来源徽标：传来源 id（kw/tx/bi…），显示本地化短名（酷我/QQ/B站…）而不是大写代号。
/// 所有显示来源的地方都应用它，避免各处各自 `toUpperCase()` 出不一致的内部代号。
class MuseloSourceBadge extends StatelessWidget {
  final String? source;
  final String type;
  const MuseloSourceBadge(this.source, {super.key, this.type = 'normal'});

  @override
  Widget build(BuildContext context) {
    // 订阅语言变化：切换语言时徽标文字跟着刷新。
    I18nScope.of(context);
    final name = sourceShortName(source);
    if (name.isEmpty) return const SizedBox.shrink();
    return MuseloBadge(name, type: type);
  }
}
