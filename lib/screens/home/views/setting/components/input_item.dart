import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../../../components/common/input.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/legacy_string.dart';
import '../../../../../utils/native_modules/keyboard.dart';
import '../../../../../theme/tokens/tokens.dart';

/// 设置页的文本输入行：编辑时只改本地文字，失焦或收起键盘时才通过 [onChanged] 提交。
class InputItem extends StatefulWidget {
  final dynamic value;
  final String label;

  /// 提交输入：(text, callback)，callback 用于回填格式化后的值。
  final void Function(String text, void Function(String value) callback)
  onChanged;
  final String? placeholder;
  final TextInputType? keyboardType;
  final bool editable;
  final bool secureTextEntry;
  final int? maxLength;
  final TextInputAction? returnKeyType;

  /// 标题与输入框同一行（输入框靠右、定宽，适合数字等短值）；默认标题在上、输入框撑满。
  final bool inline;

  /// 字段级错误说明：显示在输入框下方（红色小字，对比度 ≥4.5:1），不清空用户已输入的内容。
  final String? error;

  const InputItem({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.placeholder,
    this.keyboardType,
    this.editable = true,
    this.secureTextEntry = false,
    this.maxLength,
    this.returnKeyType,
    this.inline = false,
    this.error,
  });

  @override
  State<InputItem> createState() => _InputItemState();
}

class _InputItemState extends State<InputItem> {
  late dynamic _text = widget.value;
  final _inputKey = GlobalKey<MuseloInputState>();
  late final void Function() _removeKeyboardListener;

  void _setValue(String value) {
    if (!mounted) return;
    final newValue = value.toString();
    setState(() => _text = newValue);
  }

  // 失焦或收起键盘时提交（键盘收起时仅在本输入框仍有焦点时提交）。
  void _saveValue() {
    widget.onChanged(_text, _setValue);
  }

  @override
  void initState() {
    super.initState();
    _removeKeyboardListener = nativeKeyboard.addListener((shown, height) {
      if (shown ||
          !mounted ||
          !(_inputKey.currentState?.isFocused() ?? false)) {
        return;
      }
      widget.onChanged(_text, _setValue);
    });
  }

  @override
  void dispose() {
    _removeKeyboardListener();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant InputItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value &&
        !legacyJsonEqual(widget.value, _text)) {
      _text = legacyString(widget.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final field = MuseloInput(
      key: _inputKey,
      value: _text,
      onChangeText: (text) => setState(() => _text = text),
      backgroundColor: theme.tokens.searchField,
      borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10))),
      height: scaleSizeH(38),
      size: IosType.ptSubhead,
      textAlign: widget.inline ? TextAlign.end : TextAlign.start,
      placeholder: widget.placeholder,
      placeholderColor: IosColors.tertiaryLabel(theme),
      keyboardType: widget.keyboardType,
    // 地址等长文本提供 iOS 清除按钮
      clearBtn: widget.keyboardType == TextInputType.url,
      editable: widget.editable,
      secureTextEntry: widget.secureTextEntry,
      maxLength: widget.maxLength,
      returnKeyType: widget.returnKeyType,
      onBlur: _saveValue,
    );
    final label = MuseloText(widget.label, size: IosType.ptBody, color: IosColors.label(theme));
    final error = widget.error;
    // 错误出现时由读屏立即播报（liveRegion）
    final errorText = error == null || error.isEmpty
        ? null
        : Semantics(
            liveRegion: true,
            child: Padding(
              padding: EdgeInsets.only(top: scaleSizeH(6)),
              child: MuseloText(error, size: IosType.ptFootnote, color: IosColors.destructiveText(theme)),
            ),
          );
    if (widget.inline) {
      final row = Row(children: [
        Expanded(child: label),
        SizedBox(width: scaleSizeW(12)),
        SizedBox(width: scaleSizeW(120), child: field),
      ]);
      return IosRowShell(
        child: errorText == null
            ? row
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [row, errorText]),
      );
    }
    return IosRowShell(
      padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.rowInset, scaleSizeH(11), IosMetrics.rowInset, scaleSizeH(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [label, SizedBox(height: scaleSizeH(8)), field, ?errorText],
      ),
    );
  }
}
