import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../components/common/icon.dart';
import '../../../components/glass/glass.dart';
import '../../../config/constant.dart' as constant;
import '../../../lang/i18n.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/pixel_ratio.dart';

/// 播放详情页按钮图标对应的无障碍名称（VoiceOver 朗读）。
String? playDetailIconLabel(String icon) {
  final key = switch (icon) {
    'chevron-left' => 'back',
    'slider' => 'play_detail_setting_title',
    'comment' => 'comment_nav_title',
    'add-music' => 'list_add_sheet_title',
    'play-queue' => 'player_queue',
    'equalizer' => 'equalizer_title',
    'music_time' => 'timeout_exit_tip_off',
    'lyric-on' || 'lyric-off' => 'setting_lyric_desktop',
    'list-loop' => 'play_list_loop',
    'list-random' => 'play_list_random',
    'list-shuffle' => 'play_list_shuffle',
    'list-order' => 'play_list_order',
    'single-loop' => 'play_single_loop',
    'single' => 'play_single',
    'prevMusic' => 'play_prev',
    'nextMusic' => 'play_next',
    'play' => 'play',
    'pause' => 'pause',
    _ => null,
  };
  // switch 未覆盖的图标退回图标名本身，保证 VoiceOver 始终有可读标签。
  return key == null ? icon : i18n.t(key);
}

/// 播放详情页的图标按钮外壳：至少 44pt 的点按区域（视觉尺寸不变）、按下变淡、
/// 轻触由 [GlassPressable] 给出触感，并带上无障碍名称。
class PlayDetailIconHit extends StatelessWidget {
  final String icon;
  final double size;
  final VoidCallback onPress;
  final VoidCallback? onLongPress;
  final Widget child;

  /// 按钮本身已有按下效果（如玻璃圆形）时为 false，不再整体变淡。
  final bool fade;
  const PlayDetailIconHit({
    super.key,
    required this.icon,
    required this.size,
    required this.onPress,
    this.onLongPress,
    required this.child,
    this.fade = true,
  });

  @override
  Widget build(BuildContext context) {
    final hit = math.max(size, MuseloSize.touchTarget);
    return Semantics(
      button: true,
      label: playDetailIconLabel(icon),
      child: GlassPressable(
        onPress: onPress,
        onLongPress: onLongPress,
        builder: (context, pressed) => SizedBox.square(
          dimension: hit,
          child: Center(
            child: SizedBox.square(
              dimension: size,
              child: fade
                  ? AnimatedOpacity(
                      opacity: pressed ? 0.5 : 1,
                      duration: const Duration(milliseconds: 120),
                      child: child,
                    )
                  : child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 页头的玻璃圆形按钮：视觉直径为页头高度的 78%，点按区域至少 44pt。
class PlayDetailGlassBtn extends StatelessWidget {
  final String icon;
  final Color? color;
  final VoidCallback onPress;
  final VoidCallback? onLongPress;

  /// 图标顺时针转几个四分之一圈（只转图标，不转触控区）：收起按钮用转了 3 圈的 chevron-left 当向下箭头。
  final int iconTurns;

  /// 覆盖默认的无障碍名称。
  final String? semanticLabel;
  const PlayDetailGlassBtn({super.key, required this.icon, this.color, required this.onPress, this.onLongPress, this.iconTurns = 0, this.semanticLabel});

  /// 模态「正在播放」左上角的收起键：向下的箭头，读作「关闭」，与 iOS 音乐 App 的「正在播放」一致。
  const PlayDetailGlassBtn.dismiss({super.key, required this.onPress})
      : icon = 'chevron-left',
        color = null,
        onLongPress = null,
        iconTurns = 3,
        semanticLabel = null;

  @override
  Widget build(BuildContext context) {
    final headerHeight = scaleSizeH(constant.headerHeight);
    final d = headerHeight * 0.78;
    return Semantics(
      button: true,
      label: semanticLabel ?? (iconTurns == 3 && icon == 'chevron-left' ? i18n.t('close') : playDetailIconLabel(icon)),
      child: GlassPressable(
        onPress: onPress,
        onLongPress: onLongPress,
        builder: (context, pressed) => SizedBox(
          width: headerHeight < MuseloSize.touchTarget ? MuseloSize.touchTarget : headerHeight,
          height: headerHeight,
          child: Center(
            child: GlassSurface(
              shape: const CircleBorder(),
              shadow: false,
              child: SizedBox.square(
                dimension: d,
                child: GlassPressContent(
                  pressed: pressed,
                  shape: const CircleBorder(),
                  child: Center(child: RotatedBox(quarterTurns: iconTurns, child: MuseloIcon(icon, color: color ?? MuseloGlass.foreground(context.theme), size: 16))),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
