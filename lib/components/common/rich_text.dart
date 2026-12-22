import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../utils/native_text.dart';
import 'native_text_view.dart';
import 'native_text_backend.dart';
import 'text_shadow.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/pixel_ratio.dart';
import '../../theme/tokens/tokens.dart';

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
      final defaults = DefaultTextStyle.of(context);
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
      final encoded = nativeTextEnabled
          ? NativeRichTextData.encode(
              text,
              resolved,
              typefaceStyle: hasTypefaceStyle(style),
            )
          : null;
      if (nativeTextEnabled &&
          encoded != null &&
          (overflow == null || overflow == TextOverflow.ellipsis)) {
        return NativeTextView(
          props: {
            ...nativeRichStyle(_resolveRichStyle(resolved, text.style)),
            'text': encoded.text,
            'runs': encoded.runs,
            'lineHeightSpans': encoded.lineHeightSpans,
            'metricSpans': encoded.metricSpans,
            'selectable': selectable,
            'interactive': encoded.callbacks.isNotEmpty,
            'align': (textAlign ?? defaults.textAlign ?? TextAlign.start).name,
            if (maxLines != null) 'maxLines': maxLines,
          },
          onSpanTap: encoded.callbacks.isEmpty
              ? null
              : (index) {
                  encoded.callbacks[index]?.call();
                },
        );
      }
      final flutterText = _absoluteHeightTree(text, resolved);
      if (selectable) {
        return SelectableText.rich(
          flutterText,
          style: resolved,
          textAlign: textAlign,
          maxLines: maxLines,
          // 同 MuseloText：iOS 上别让文字自身的滚动吃掉列表的竖向拖动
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

TextSpan _absoluteHeightTree(TextSpan node, TextStyle parent) {
  final resolved = _resolveRichStyle(parent, node.style);
  final normal = parent.merge(node.style);
  final own = resolved.height == normal.height
      ? node.style
      : (node.style ?? const TextStyle()).copyWith(height: resolved.height);
  return TextSpan(
    text: node.text,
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

bool hasTypefaceStyle(TextStyle? style) =>
    style?.fontFamily != null ||
    style?.fontWeight != null ||
    style?.fontStyle != null;

Map<String, Object?> nativeRichStyle(TextStyle style) {
  final size = style.fontSize ?? 14.0;
  final shadow = style.shadows?.isNotEmpty == true
      ? style.shadows!.first
      : null;
  return {
    'fontSize': size,
    'color': (style.color ?? const Color(0xff000000)).toARGB32(),
    'weight': ((style.fontWeight ?? FontWeight.w400).index + 1) * 100,
    'italic': style.fontStyle == FontStyle.italic,
    'underline': style.decoration?.contains(TextDecoration.underline) == true,
    'strikethrough':
        style.decoration?.contains(TextDecoration.lineThrough) == true,
    if (style.fontFamily != null) 'family': style.fontFamily,
    if (style.height != null) 'lineHeight': size * style.height!,
    'letterSpacing': style.letterSpacing ?? 0.0,
    if (shadow != null) ...{
      'shadowColor': shadow.color.toARGB32(),
      'shadowDx': shadow.offset.dx,
      'shadowDy': shadow.offset.dy,
      'shadowRadius': shadow.blurRadius,
    },
  };
}

class NativeRichTextData {
  final String text;
  final List<Map<String, Object?>> runs;
  final Map<int, VoidCallback> callbacks;
  final List<Map<String, Object?>> lineHeightSpans;
  final List<Map<String, Object?>> metricSpans;
  NativeRichTextData(
    this.text,
    this.runs,
    this.callbacks,
    this.lineHeightSpans,
    this.metricSpans,
  );

  /// Android indexes String spans in UTF-16 code units, as Dart does.
  /// Recognizers remain owned and disposed by the caller, just like Text.rich.
  static NativeRichTextData? encode(
    TextSpan root,
    TextStyle base, {
    bool? typefaceStyle,
  }) {
    final buffer = StringBuffer();
    final runs = <Map<String, Object?>>[];
    final callbacks = <int, VoidCallback>{};
    final lineHeightSpans = <Map<String, Object?>>[];
    final metricSpans = <Map<String, Object?>>[];
    bool supported = true;
    void visit(
      InlineSpan span,
      TextStyle inherited,
      bool inheritedTypeface,
      double? inheritedHeight, {
      bool root = false,
    }) {
      if (span is! TextSpan ||
          span.semanticsLabel != null ||
          span.locale != null ||
          span.onEnter != null ||
          span.onExit != null ||
          (span.recognizer != null &&
              span.recognizer is! TapGestureRecognizer)) {
        supported = false;
        return;
      }
      final style = _resolveRichStyle(inherited, span.style);
      final height = span.style?.height != null
          ? span.style!.height! * (style.fontSize ?? 14)
          : span.style?.inherit == false
          ? null
          : inheritedHeight;
      final nodeStart = buffer.length;
      final styledTypeface =
          (span.style?.inherit != false && inheritedTypeface) ||
          hasTypefaceStyle(span.style);
      if ((style.shadows?.length ?? 0) > 1 ||
          style.foreground != null ||
          style.background != null ||
          style.backgroundColor != null ||
          style.wordSpacing != null ||
          style.fontFeatures != null ||
          style.fontVariations != null ||
          style.decoration == TextDecoration.overline ||
          (style.decoration != null &&
              style.decoration != TextDecoration.none &&
              style.decorationColor != null &&
              style.decorationColor != style.color)) {
        supported = false;
        return;
      }
      final value = nativeText(span.text ?? '');
      if (value.isNotEmpty) {
        final start = buffer.length;
        buffer.write(value);
        final callback = (span.recognizer as TapGestureRecognizer?)?.onTap;
        final index = runs.length;
        if (callback != null) callbacks[index] = callback;
        runs.add({
          ...(nativeRichStyle(style)..remove('lineHeight')),
          if (height != null) 'lineHeight': height,
          'typefaceStyle': styledTypeface,
          'start': start,
          'end': buffer.length,
          if (callback != null) 'link': index,
        });
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style, styledTypeface, height);
      }
      if (root ||
          span.style?.fontSize != null ||
          span.style?.letterSpacing != null ||
          hasTypefaceStyle(span.style) ||
          span.style?.inherit == false) {
        metricSpans.add({
          ...nativeRichStyle(style),
          'start': nodeStart,
          'end': buffer.length,
          'typefaceStyle': styledTypeface,
          'explicitTypeface':
              hasTypefaceStyle(span.style) ||
              (root && (typefaceStyle ?? hasTypefaceStyle(base))),
          if (!root) ...{
            'parentFontSize': inherited.fontSize ?? 14,
            'parentLetterSpacing': inherited.letterSpacing ?? 0,
          },
        });
      }
      if (height != null && (root || span.style?.height != null)) {
        lineHeightSpans.add({
          'start': nodeStart,
          'end': buffer.length,
          'lineHeight': height,
          if (!root && inheritedHeight != null)
            'parentLineHeight': inheritedHeight,
        });
      }
    }

    visit(
      root,
      base,
      typefaceStyle ?? hasTypefaceStyle(base),
      base.height == null ? null : base.height! * (base.fontSize ?? 14),
      root: true,
    );
    return supported
        ? NativeRichTextData(
            buffer.toString(),
            runs,
            callbacks,
            lineHeightSpans,
            metricSpans,
          )
        : null;
  }
}
