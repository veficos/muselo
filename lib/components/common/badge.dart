import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/source_name.dart';
import 'text.dart';

/// 小号彩色标签。[type] 取 'normal' | 'secondary' | 'tertiary'，对应主题里的三种徽标色。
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

/// 来源徽标：传入来源 id（kw / tx / bi …），显示本地化短名（酷我 / QQ / B站 …）而不是大写代号。
/// 凡是显示来源的地方都应使用它，避免各处自己 `toUpperCase()` 出不一致的内部代号。
/// 来源没有可显示的名字时不占位。
class MuseloSourceBadge extends StatelessWidget {
  final String? source;
  final String type;
  const MuseloSourceBadge(this.source, {super.key, this.type = 'normal'});

  @override
  Widget build(BuildContext context) {
    // 依赖语言作用域：切换语言时徽标文字随之刷新。
    I18nScope.of(context);
    final name = sourceShortName(source);
    if (name.isEmpty) return const SizedBox.shrink();
    return MuseloBadge(name, type: type);
  }
}
