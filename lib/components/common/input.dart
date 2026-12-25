import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MaxLengthEnforcement;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../../utils/pixel_ratio.dart';
import 'button.dart';
import '../../theme/tokens/tokens.dart';

/// 通用文本输入框。可受控（传 [value]，外部变化时同步并把光标移到末尾）或传入外部 [controller]；
/// 都不传时内部自建控制器。可选尾部清除按钮（[clearBtn]）。
/// 通过 [MuseloInputState] 的 blur / focus / isFocused 控制焦点。
class MuseloInput extends StatefulWidget {
  final dynamic value;
  final TextEditingController? controller;
  final ValueChanged<String>? onChangeText;
  final VoidCallback? onClearText;
  final ValueChanged<String>? onSubmitEditing;
  final VoidCallback? onBlur;
  final VoidCallback? onFocus;
  final bool clearBtn;
  final Iterable<String>? autofillHints;

  /// 字号的设计尺寸（经 setSpText 缩放），默认 14。
  final double size;
  final String? placeholder;
  final bool multiline;
  final int? numberOfLines;
  final bool autoFocus;
  final bool editable;
  final bool secureTextEntry;
  final TextInputType? keyboardType;
  final TextInputAction? returnKeyType;
  final TextAlign textAlign;
  final TextAlignVertical? textAlignVertical;
  final int? maxLength;

  /// 外观：背景、圆角、高度、内边距。高度为逻辑像素，单行默认 scaleSizeH(32)，多行默认随内容自适应。
  final Color? backgroundColor;
  final BorderRadius? borderRadius;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final double? minWidth;
  final Color? color;

  /// 占位文字颜色，默认用主题的三级文字色（labelTertiary）。
  final Color? placeholderColor;
  final bool expand;

  const MuseloInput({
    super.key,
    this.value,
    this.controller,
    this.onChangeText,
    this.onClearText,
    this.onSubmitEditing,
    this.onBlur,
    this.onFocus,
    this.clearBtn = false,
    this.autofillHints,
    this.size = 14,
    this.placeholder,
    this.multiline = false,
    this.numberOfLines,
    this.autoFocus = false,
    this.editable = true,
    this.secureTextEntry = false,
    this.keyboardType,
    this.returnKeyType,
    this.textAlign = TextAlign.start,
    this.textAlignVertical,
    this.maxLength,
    this.backgroundColor,
    this.placeholderColor,
    this.borderRadius,
    this.height,
    this.padding,
    this.minWidth,
    this.color,
    this.expand = true,
  });

  @override
  State<MuseloInput> createState() => MuseloInputState();
}

class MuseloInputState extends State<MuseloInput> {
  late TextEditingController _controller;
  late bool _ownsController;
  final FocusNode _focusNode = FocusNode();
  bool _wasFocused = false;

  void blur() => _focusNode.unfocus();
  void focus() => _focusNode.requestFocus();
  bool isFocused() => _focusNode.hasFocus;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller =
        widget.controller ??
        TextEditingController(
          text: widget.value is String ? widget.value as String : '',
        );
    _focusNode.addListener(_handleFocus);
  }

  void _handleFocus() {
    final focused = _focusNode.hasFocus;
    if (focused == _wasFocused) return;
    _wasFocused = focused;
    if (focused) {
      widget.onFocus?.call();
    } else {
      widget.onBlur?.call();
    }
  }

  @override
  void didUpdateWidget(covariant MuseloInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      final previousValue = _controller.value;
      if (_ownsController) _controller.dispose();
      _ownsController = widget.controller == null;
      _controller =
          widget.controller ?? TextEditingController.fromValue(previousValue);
    }
    if (widget.value is String && widget.value != _controller.text) {
      final v = widget.value as String;
      _controller.value = TextEditingValue(
        text: v,
        selection: TextSelection.collapsed(offset: v.length),
      );
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocus);
    _focusNode.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  /// iOS 清除按钮：位于输入框内尾部，仅在有文字且可编辑时出现，图标为圆形叉号（HIG text fields：提供清除按钮）。
  /// 手机端命中区 44×44pt（输入框更矮时会被父级约束压到输入框高度，命中区无法超出输入框），叉号保持 17pt；
  /// 桌面端命中区 30pt。
  Widget _clearButton(MuseloTheme theme) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _controller,
      builder: (context, value, _) {
        if (!widget.editable || value.text.isEmpty) return const SizedBox.shrink();
        return Semantics(
          button: true,
          label: i18n.t('input_clear_text'),
          excludeSemantics: true,
          child: MuseloTouchableOpacity(
            onPress: _clearText,
            child: SizedBox(
              width: isDesktopPlatform ? scaleSizeW(30) : MuseloSize.touchTarget,
              height: isDesktopPlatform ? scaleSizeH(30) : MuseloSize.touchTarget,
              child: Center(
                child: Icon(
                  CupertinoIcons.clear_circled_solid,
                  color: theme.tokens.labelTertiary,
                  size: scaleSizeW(17),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _clearText() {
    _controller.clear();
    widget.onChangeText?.call('');
    widget.onClearText?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final fs = setSpText(widget.size);
    final h = widget.multiline
        ? widget.height
        : (widget.height ?? scaleSizeH(32));
    final field = TextField(
      controller: _controller,
      focusNode: _focusNode,
      autofocus: widget.autoFocus,
      enabled: widget.editable,
      obscureText: widget.secureTextEntry,
      textCapitalization: TextCapitalization.none,
      autofillHints: widget.autofillHints,
      keyboardType:
          widget.keyboardType ??
          (widget.multiline ? TextInputType.multiline : TextInputType.text),
      textInputAction: widget.returnKeyType,
      maxLines: widget.multiline
          ? (h != null ? null : widget.numberOfLines)
          : 1,
      minLines: widget.multiline && h == null ? widget.numberOfLines : null,
      expands: widget.multiline && h != null,
      maxLength: widget.maxLength,
      // Windows 默认 enforced：输入法组字过程中也按长度截断，导致中文输入法在有长度限制的框里打不进字；
      // 改为组字结束后再截断（与 macOS / Linux 默认一致）。
      maxLengthEnforcement: defaultTargetPlatform == TargetPlatform.windows
          ? MaxLengthEnforcement.truncateAfterCompositionEnds
          : null,
      textAlign: widget.textAlign,
      // 单行框按内容收缩，由外层 Container 上下居中。桌面上弹窗位于 MaterialApp 之外，拿到的是桌面默认的紧凑
      // VisualDensity，收起式 InputDecorator 用 center 会把文字往下挤约 4pt，改用 top 才真正居中
      // （手机端两者结果相同，保持 center）。
      textAlignVertical:
          widget.textAlignVertical ??
          (widget.multiline || isDesktopPlatform ? TextAlignVertical.top : TextAlignVertical.center),
      onChanged: widget.onChangeText,
      onSubmitted: widget.onSubmitEditing,
      cursorColor: theme.tokens.accentSolid,
      style: TextStyle(
        color: widget.color ?? theme.tokens.label,
        fontSize: fs,
        fontFamily: museloTypography.family,
        // 桌面端使用随包字体自带的行度量（已让文字在行框里上下居中），不另设行高。
        height: widget.multiline || isDesktopPlatform ? null : 1.2,
      ),
      decoration: InputDecoration(
        isDense: true,
        isCollapsed: true,
        counterText: '',
        hintText: widget.placeholder,
        hintStyle: TextStyle(
          color: widget.placeholderColor ?? theme.tokens.labelTertiary,
          fontSize: fs,
          fontFamily: museloTypography.family,
        ),
        border: InputBorder.none,
        contentPadding:
            widget.padding ??
            EdgeInsetsDirectional.only(
              start: scaleSizeW(10),
              top: widget.multiline ? scaleSizeH(3) : 0,
              bottom: widget.multiline ? scaleSizeH(3) : 0,
            ),
      ),
    );
    Widget input = Container(
      height: h,
      constraints: widget.minWidth != null
          ? BoxConstraints(minWidth: widget.minWidth!)
          : null,
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        borderRadius: widget.borderRadius ?? BorderRadius.circular(MuseloRadius.scaled(10)),
      ),
      alignment: widget.multiline ? AlignmentDirectional.topStart : AlignmentDirectional.centerStart,
      child: TextSelectionTheme(
        data: TextSelectionThemeData(
          selectionColor: theme.tokens.accentSolid.withValues(alpha: 0.3),
          selectionHandleColor: theme.tokens.accentSolid,
        ),
        child: widget.clearBtn
            ? Row(children: [Expanded(child: field), _clearButton(theme)])
            : field,
      ),
    );
    input = MergeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.editable ? focus : null,
        child: input,
      ),
    );
    return input;
  }
}
