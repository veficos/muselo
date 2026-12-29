import 'package:flutter/material.dart';
import '../../utils/native_text.dart';
import 'text_shadow.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/pixel_ratio.dart';
import '../../theme/tokens/tokens.dart';

/// 富文本：默认样式与 [MuseloText] 一致（主题字体、15 设计字号、全局文字阴影开关），[style] 覆盖在其上。
/// [MuseloRichText.selectable] 构造可选中复制的版本。
class MuseloRichText extends StatelessWidget {
  final TextSpan text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool selectable;
  const MuseloRichText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  }) : selectable = false;
  const MuseloRichText.selectable(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
  }) : selectable = true,
       overflow = null;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: textShadowNotifier,
    builder: (context, shadow, _) {
      final resolved = TextStyle(
        inherit: false,
        fontSize: setSpText(15),
        fontFamily: museloTypography.family,
        textBaseline: TextBaseline.alphabetic,
        color: context.theme.tokens.label,
        shadows: shadow
            ? [
                Shadow(
                  color: context.theme.tokens.textShadow,
                  offset: const Offset(.2, .2),
                  blurRadius: 2,
                ),
              ]
            : null,
      ).merge(style);
      final flutterText = _absoluteHeightTree(text, resolved);
      if (selectable) {
        return SelectableText.rich(
          flutterText,
          style: resolved,
          textAlign: textAlign,
          maxLines: maxLines,
          // 同 MuseloText：iOS 上不让文字自身的滚动吃掉列表的竖向拖动。
          scrollPhysics: const NeverScrollableScrollPhysics(),
        );
      }
      return Text.rich(
        flutterText,
        style: resolved,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      );
    },
  );
}

// Flutter 的 height 是字号倍数，而原 RN 的 lineHeight 是绝对值：子 span 只改字号、没设行高时，
// 按父级的绝对行高换算出新的倍数，保持行距不变。
TextStyle _resolveRichStyle(TextStyle parent, TextStyle? own) {
  final merged = parent.merge(own);
  if (own?.inherit != false &&
      own?.height == null &&
      parent.height != null &&
      (merged.fontSize ?? 14) > 0) {
    return merged.copyWith(
      height:
          parent.height! * (parent.fontSize ?? 14) / (merged.fontSize ?? 14),
    );
  }
  return merged;
}

// 递归重建 span 树：套用上面的行高换算，并把文字过一遍 nativeText。
TextSpan _absoluteHeightTree(TextSpan node, TextStyle parent) {
  final resolved = _resolveRichStyle(parent, node.style);
  final normal = parent.merge(node.style);
  final own = resolved.height == normal.height
      ? node.style
      : (node.style ?? const TextStyle()).copyWith(height: resolved.height);
  return TextSpan(
    text: node.text == null ? null : nativeText(node.text!),
    style: own,
    children: node.children
        ?.map(
          (child) =>
              child is TextSpan ? _absoluteHeightTree(child, resolved) : child,
        )
        .toList(),
    recognizer: node.recognizer,
    mouseCursor: node.mouseCursor,
    onEnter: node.onEnter,
    onExit: node.onExit,
    semanticsLabel: node.semanticsLabel,
    semanticsIdentifier: node.semanticsIdentifier,
    locale: node.locale,
    spellOut: node.spellOut,
  );
}
