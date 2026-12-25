import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../../components/common/button.dart';
import '../../../../../../core/common.dart';
import '../../../../../../core/desktop_lyric.dart' show desktopLyricThemeColor, setDesktopLyricColor;
import '../../../../../../lang/i18n.dart';
import '../../../../../../theme/color_parser.dart';
import '../../../../../../components/common/text.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/pixel_ratio.dart';

/// 可选配色：[已播放颜色, 描影颜色]。第一项「跟随主题」的两种颜色都取当前主题（见 core/desktop_lyric.dart）。
const _themes = [
  [desktopLyricThemeColor, desktopLyricThemeColor],
  ['#08e664', 'rgba(0,0,0,0.6)'],
  ['#fffa12', 'rgba(0,0,0,0.6)'],
  ['#019ce4', 'rgba(0,0,0,0.6)'],
  ['#ff1222', 'rgba(0,0,0,0.6)'],
  ['#ef6976', 'rgba(0,0,0,0.6)'],
  ['#c851d4', 'rgba(0,0,0,0.6)'],
  ['#ffa600', 'rgba(0,0,0,0.6)'],
  ['#000000', '#ffffff'],
  ['#ffffff', 'rgba(0,0,0,0.6)'],
];

/// 一个颜色选项：圆形色块，选中时外圈一道主色环。
class _ThemeItem extends StatelessWidget {
  final List<String> color;
  final bool active;
  final void Function(List<String> color) change;
  const _ThemeItem({required this.color, required this.active, required this.change});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final d = scaleSizeW(30);
    final follow = color[0] == desktopLyricThemeColor;
    final c = follow ? theme.tokens.accentSolid : parseColor(color[0]);
    return Semantics(
      button: true,
      selected: active,
      label: follow ? context.t('setting_lyric_desktop_theme_follow') : color[0],
      child: MuseloTouchableOpacity(
        activeOpacity: 0.6,
        onPress: () {
          IosHaptics.selection();
          change(color);
        },
        // 色块 30pt（连同选中环 38pt），触控区补足到 44pt
        child: SizedBox.square(
          dimension: IosMetrics.touchTarget,
          child: Center(
            child: Container(
              width: d + scaleSizeW(8),
              height: d + scaleSizeW(8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: active ? theme.tokens.accentSolid : MuseloColors.transparent, width: scaleSizeW(2)),
              ),
              child: Container(
                width: d,
                height: d,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(color: IosColors.separator(theme), width: 0.5),
                ),
                child: follow ? Icon(CupertinoIcons.paintbrush_fill, size: d * 0.5, color: theme.tokens.onAccent) : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 桌面歌词颜色：卡片中的一行，标题在上，颜色在下排成一行（放不下时换行）。
/// 选中项按颜色值比较；「跟随主题」只与自身匹配。
class Theme extends StatelessWidget {
  const Theme({super.key});

  void _setThemeDesktopLyric(List<String> color) {
    setDesktopLyricColor(null, color[0], color[1]).then((_) {
      updateSetting({'desktopLyric.style.lyricPlayedColor': color[0], 'desktopLyric.style.lyricShadowColor': color[1]});
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return IosRowShell(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.rowInset, scaleSizeH(11), IosMetrics.rowInset, scaleSizeH(11)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          MuseloText(context.t('setting_lyric_desktop_theme'), size: IosType.ptBody, color: IosColors.label(theme)),
          SizedBox(height: scaleSizeH(8)),
          SettingValueBuilder<dynamic>(
            settingKey: 'desktopLyric.style.lyricPlayedColor',
            builder: (context, played) => Wrap(
              children: [
                for (final c in _themes)
                  _ThemeItem(
                    color: c,
                    active:
                        played != null &&
                        (played == desktopLyricThemeColor || c[0] == desktopLyricThemeColor ? played == c[0] : parseColor(played.toString()).toARGB32() == parseColor(c[0]).toARGB32()),
                    change: _setThemeDesktopLyric,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
