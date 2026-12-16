import 'package:flutter/material.dart';

import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/native_text.dart';
import '../../utils/pixel_ratio.dart';
import 'text_shadow.dart';
import 'native_text_view.dart';
import 'native_text_backend.dart';
import '../../theme/tokens/tokens.dart';

/// 系统「粗体文字」辅助功能开启时，把字重上调约两档（+200），
/// 让所有文字跟随该设置变粗。null 视为常规 w400。
FontWeight _bolderForAccessibility(FontWeight? w) {
  final i = (w ?? FontWeight.w400).index;
  return FontWeight.values[(i + 2).clamp(0, FontWeight.values.length - 1)];
}

class MuseloText extends StatelessWidget {
  final String text;

  /// 字体大小（设计尺寸，经过 setSpText），默认 15
  final double size;
  final Color? color;
  final int? numberOfLines;
  final TextAlign? textAlign;
  final FontWeight? fontWeight;
  final double? lineHeight;
  final TextStyle? style;
  final bool selectable;
  const MuseloText(
    this.text, {
    super.key,
    this.size = 15,
    this.color,
    this.numberOfLines,
    this.textAlign,
    this.fontWeight,
    this.lineHeight,
    this.style,
    this.selectable = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ValueListenableBuilder<bool>(
      valueListenable: textShadowNotifier,
      builder: (context, shadow, _) {
        final fs = setSpText(size);
        final weight = MediaQuery.boldTextOf(context) ? _bolderForAccessibility(fontWeight) : fontWeight;
        var s = TextStyle(
          fontSize: fs,
          fontFamily: museloTypography.family,
          color: color ?? theme.tokens.label,
          fontWeight: weight,
          height: lineHeight != null ? setSpText(lineHeight!) / fs : null,
          shadows: shadow
              ? [
                  Shadow(
                    color: theme.tokens.textShadow,
                    offset: const Offset(0.2, 0.2),
                    blurRadius: 2,
                  ),
                ]
              : null,
        );
        if (style != null) s = s.merge(style);
        if (nativeTextEnabled) {
          final shadowStyle = s.shadows?.isNotEmpty == true
              ? s.shadows!.first
              : null;
          return NativeTextView(
            props: {
              'text': nativeText(text),
              'fontSize': s.fontSize ?? fs,
              'color': s.color!.toARGB32(),
              'weight':
                  (s.fontWeight?.index ?? FontWeight.w400.index) * 100 + 100,
              'italic': s.fontStyle == FontStyle.italic,
              'selectable': selectable,
              if (s.decoration?.contains(TextDecoration.underline) == true)
                'underline': true,
              if (s.decoration?.contains(TextDecoration.lineThrough) == true)
                'strikethrough': true,
              if (s.fontFamily != null) 'family': s.fontFamily,
              if (numberOfLines != null) 'maxLines': numberOfLines,
              if (textAlign != null) 'align': textAlign!.name,
              if (style?.height != null)
                'lineHeight': (s.fontSize ?? fs) * style!.height!
              else if (lineHeight != null)
                'lineHeight': setSpText(lineHeight!),
              if (s.letterSpacing != null) 'letterSpacing': s.letterSpacing,
              if (shadowStyle != null) ...{
                'shadowColor': shadowStyle.color.toARGB32(),
                'shadowDx': shadowStyle.offset.dx,
                'shadowDy': shadowStyle.offset.dy,
                'shadowRadius': shadowStyle.blurRadius,
              },
            },
          );
        }
        if (selectable) {
          return SelectableText(
            nativeText(text),
            style: s,
            maxLines: numberOfLines,
            textAlign: textAlign,
          );
        }
        return Text(
          nativeText(text),
          style: s,
          maxLines: numberOfLines,
          overflow: numberOfLines != null ? TextOverflow.ellipsis : null,
          textAlign: textAlign,
        );
      },
    );
  }
}
