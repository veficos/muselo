import 'package:flutter/material.dart';

import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/native_text.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import 'text_shadow.dart';
import '../../theme/tokens/tokens.dart';

// 系统「粗体文字」辅助功能开启时把字重上调两档（约 +200），让所有文字随之变粗；null 视为常规 w400。
FontWeight _bolderForAccessibility(FontWeight? w) {
  final i = (w ?? FontWeight.w400).index;
  return FontWeight.values[(i + 2).clamp(0, FontWeight.values.length - 1)];
}

/// 界面框架（标签栏、导航栏、迷你播放器）的文字缩放区域：把系统「文字大小」夹到 [chromeTextScaleMax]，
/// 使「用户字号 × 系统文字大小」不超过 [kChromeScaleCap]。内容文字不受影响，照常随系统放大
/// （HIG：优先放大内容，而不是框架）。
class ChromeTextScaling extends StatelessWidget {
  final Widget child;
  const ChromeTextScaling({super.key, required this.child});

  @override
  Widget build(BuildContext context) =>
      MediaQuery.withClampedTextScaling(maxScaleFactor: chromeTextScaleMax, child: child);
}

/// 应用统一的文字组件：主题字体与颜色、全局文字阴影开关、系统文字大小与粗体辅助功能、手机端最小字号。
/// 设置 [numberOfLines] 时超出部分以省略号结尾；[selectable] 时可选中复制。
class MuseloText extends StatelessWidget {
  final String text;

  /// 字号的设计尺寸（经 setSpText 缩放），默认 15。
  final double size;
  final Color? color;
  final int? numberOfLines;
  final TextAlign? textAlign;
  final FontWeight? fontWeight;
  /// 行高的设计尺寸（与 [size] 同一单位，不是倍数）。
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
        // 系统文字大小通过 MediaQuery.textScaler 叠加（依赖它，修改系统设置时会实时重建）；
        // 框架区域已被 ChromeTextScaling 夹过，内容文字上限为 kMaxSystemTextScale。
        final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: kMaxSystemTextScale);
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
        // 调用方用 style 直接给了更小的字号时，同样守住手机端最小字号（在系统缩放之前）。
        if (!isDesktopPlatform && (s.fontSize ?? fs) < kMinMobileTextSize) {
          s = s.copyWith(fontSize: kMinMobileTextSize);
        }
        if (selectable) {
          return SelectableText(
            nativeText(text),
            style: s,
            textScaler: scaler,
            maxLines: numberOfLines,
            textAlign: textAlign,
            // 可选中文字内部自带竖向 Scrollable；iOS 回弹物理即使内容放得下也会接住拖动，
            // 导致列表里滑过这段文字时只在原地回弹、页面不动，所以关掉它自身的滚动。
            scrollPhysics: const NeverScrollableScrollPhysics(),
          );
        }
        return Text(
          nativeText(text),
          style: s,
          textScaler: scaler,
          maxLines: numberOfLines,
          overflow: numberOfLines != null ? TextOverflow.ellipsis : null,
          textAlign: textAlign,
        );
      },
    );
  }
}
