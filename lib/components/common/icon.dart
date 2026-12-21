import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../theme/appearance.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import 'icon_codes.dart';
import 'text_shadow.dart';
import '../../theme/tokens/tokens.dart';

/// Muselo：播放相关的图标改用 SF Symbols 风格（与导航胶囊、设置页的 Cupertino 图标同一套），
/// 名称保持不变，按名称取图标的调用方不受影响。
const _symbolIcons = <String, IconData>{
  'play': CupertinoIcons.play_fill,
  'pause': CupertinoIcons.pause_fill,
  'prevMusic': CupertinoIcons.backward_fill,
  'nextMusic': CupertinoIcons.forward_fill,
  'dots-vertical': CupertinoIcons.ellipsis,
  'comment': CupertinoIcons.chat_bubble_text,
  'add-music': CupertinoIcons.text_badge_plus,
  'list-loop': CupertinoIcons.repeat,
  'single-loop': CupertinoIcons.repeat_1,
  'list-random': CupertinoIcons.shuffle,
  // 假随机：随机图标右上角加「1」角标（每首播放一次），见 MuseloIcon
  'list-shuffle': CupertinoIcons.shuffle,
  'list-order': CupertinoIcons.list_bullet,
  'single': CupertinoIcons.arrow_right_to_line,
  'lyric-on': CupertinoIcons.quote_bubble_fill,
  'lyric-off': CupertinoIcons.quote_bubble,
  'music_time': CupertinoIcons.timer,
  'slider': CupertinoIcons.slider_horizontal_3,
  'play-queue': CupertinoIcons.music_note_list,
  'equalizer': CupertinoIcons.waveform,
};

/// 主题图标风格的线框 / 实心版本（见 theme-runtime.js 的 muselo.icons）。
/// 歌词开关用实心与线框区分状态，不随风格变化，因此不在此表中。
const _symbolVariants = <String, (IconData, IconData)>{
  'play': (CupertinoIcons.play, CupertinoIcons.play_fill),
  'pause': (CupertinoIcons.pause, CupertinoIcons.pause_fill),
  'prevMusic': (CupertinoIcons.backward, CupertinoIcons.backward_fill),
  'nextMusic': (CupertinoIcons.forward, CupertinoIcons.forward_fill),
  'comment': (CupertinoIcons.chat_bubble_text, CupertinoIcons.chat_bubble_text_fill),
  'music_time': (CupertinoIcons.timer, CupertinoIcons.timer_fill),
};

/// 按当前主题的图标风格取符号图标：default 保持原样，outline 全线框，fill 全实心。
IconData? symbolIcon(String name) {
  final v = _symbolVariants[name];
  if (v != null) {
    switch (museloAppearance.iconStyle) {
      case 'outline':
        return v.$1;
      case 'fill':
        return v.$2;
    }
  }
  return _symbolIcons[name];
}

/// 线框 / 实心成对的图标（导航等）按主题图标风格取值：default 为 [active] 时实心，outline 始终线框，fill 始终实心。
IconData styledIcon((IconData, IconData) pair, bool active) => switch (museloAppearance.iconStyle) {
      'outline' => pair.$1,
      'fill' => pair.$2,
      _ => active ? pair.$2 : pair.$1,
    };

class MuseloIcon extends StatelessWidget {
  final String name;
  /// 设计尺寸（会经过 scaleSizeW 缩放），默认 15
  final double size;
  /// 原始尺寸（不缩放）
  final double? rawSize;
  final Color? color;
  const MuseloIcon(this.name, {super.key, this.size = 15, this.rawSize, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final s = rawSize ?? scaleSizeW(size);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final px = s * dpr;
    final box = ((px * 973 / 1024).ceil() + (px * 64 / 1024).ceil()) / dpr;
    final lineHeight = s > 0 ? box / s : 1.0;
    final symbol = symbolIcon(name);
    if (symbol != null) {
      return SizedBox(
        width: s,
        height: box,
        child: OverflowBox(
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: name == 'list-shuffle'
              ? _badgedIcon(symbol, s, color ?? theme.tokens.label, '1')
              : Icon(symbol, size: s * 0.92, color: color ?? theme.tokens.label),
        ),
      );
    }
    final code = iconCodes[name];
    if (code == null) return SizedBox(width: s, height: box);
    return ValueListenableBuilder<bool>(
      valueListenable: textShadowNotifier,
      builder: (context, shadow, _) => Text(
        String.fromCharCode(code),
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontFamily: 'icomoon',
          fontSize: s,
          height: lineHeight,
          leadingDistribution: TextLeadingDistribution.proportional,
          color: color ?? theme.tokens.label,
          shadows: shadow ? [Shadow(color: theme.tokens.textShadow, offset: const Offset(0.2, 0.2), blurRadius: 2)] : null,
        ),
      ),
    );
  }
}

/// 右上角带小字角标的符号图标（如假随机的「1」），角标随图标尺寸缩放
Widget _badgedIcon(IconData icon, double size, Color color, String badge) => SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Center(child: Icon(icon, size: size * 0.92, color: color)),
        Positioned(
          right: -size * 0.14,
          top: -size * 0.12,
          child: Text(
            badge,
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: size * 0.42, height: 1, fontWeight: FontWeight.w700, color: color),
          ),
        ),
      ]),
    );
