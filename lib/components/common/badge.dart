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
    // 本地与网盘歌曲由歌名后的 [MuseloOriginBadge] 标明，这里不再显示 LOCAL / CLOUD 这类内部代号。
    if (source == 'local' || source == 'cloud') return const SizedBox.shrink();
    final name = sourceShortName(source);
    if (name.isEmpty) return const SizedBox.shrink();
    return MuseloBadge(name, type: type);
  }
}

/// 歌曲的来源类别：在线平台、本机文件、网盘（含网络存储与媒体服务器）。
enum SongOrigin { online, local, cloud }

/// 按 source 判断来源类别：`local` 为本地，`cloud` 为网盘，其余（kw / tx / 平台脚本的 id …）都是在线。
SongOrigin songOriginOf(String? source) => switch (source) {
      'local' => SongOrigin.local,
      'cloud' => SongOrigin.cloud,
      _ => SongOrigin.online,
    };

/// 歌名后的来源小标注：「在线」「本地」「网盘」。
///
/// 用细描边、不填色的样式，和音质、平台等彩色徽标区分开：一眼看出这首歌从哪来，又不和它们抢视觉。
class MuseloOriginBadge extends StatelessWidget {
  final String? source;
  const MuseloOriginBadge(this.source, {super.key});

  @override
  Widget build(BuildContext context) {
    I18nScope.of(context);
    final tokens = context.theme.tokens;
    final text = i18n.t(switch (songOriginOf(source)) {
      SongOrigin.online => 'song_origin_online',
      SongOrigin.local => 'song_origin_local',
      SongOrigin.cloud => 'song_origin_cloud',
    });
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          side: BorderSide(color: tokens.labelTertiary, width: 0.7),
          borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(4))),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: scaleSizeW(3.5)),
        child: MuseloText(text, size: MuseloType.ptCaption2, color: tokens.labelSecondary),
      ),
    );
  }
}

/// 歌名一行：歌名（过长时省略）后面紧跟 [MuseloOriginBadge]。
class MuseloTitleWithOrigin extends StatelessWidget {
  final Widget title;
  final String? source;
  const MuseloTitleWithOrigin({super.key, required this.title, required this.source});

  @override
  Widget build(BuildContext context) => Row(children: [
        Flexible(child: title),
        SizedBox(width: scaleSizeW(5)),
        MuseloOriginBadge(source),
      ]);
}
