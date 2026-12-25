import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show TextInputAction, TextInputType;
import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/pixel_ratio.dart';
import '../common/input.dart';
import 'ios_alert.dart';

/// 弹出带单行输入框的 iOS 提示框，确认时返回输入框中的原始文字；取消、点遮罩关闭或 [validator] 不通过时返回 null。
///
/// 输入框打开后自动聚焦，按回车等同确认。
Future<String?> showIosTextPrompt({
  required BuildContext context,
  required String title,
  String message = '',
  String initialText = '',
  String? placeholder,
  int? maxLength,
  String? confirmLabel,
  TextInputType? keyboardType,

  /// 确认时的校验，返回 false 则结果视为取消（例如要求输入数字）。
  bool Function(String text)? validator,
}) async {
  final controller = TextEditingController(text: initialText);
  // 默认全选原有文字，直接输入即替换。但 Windows 中文输入法在整段选中状态下开始组字会打不进字
  // （曾导致重命名列表时改不了名），所以 Windows 改为光标放在末尾，需要时再 Ctrl+A。
  controller.selection = defaultTargetPlatform == TargetPlatform.windows
      ? TextSelection.collapsed(offset: controller.text.length)
      : TextSelection(baseOffset: 0, extentOffset: controller.text.length);
  try {
    final result = await showIosAlert(
      context: context,
      title: title,
      message: message,
      content: _PromptField(controller: controller, placeholder: placeholder, maxLength: maxLength, keyboardType: keyboardType),
      actions: [
        IosAlertAction(i18n.t('cancel'), cancel: true),
        IosAlertAction(confirmLabel ?? i18n.t('confirm'), preferred: true),
      ],
    );
    if (result != 1) return null;
    if (validator != null && !validator(controller.text)) return null;
    return controller.text;
  } finally {
    controller.dispose();
  }
}

class _PromptField extends StatefulWidget {
  final TextEditingController controller;
  final String? placeholder;
  final int? maxLength;
  final TextInputType? keyboardType;
  const _PromptField({required this.controller, this.placeholder, this.maxLength, this.keyboardType});
  @override
  State<_PromptField> createState() => _PromptFieldState();
}

class _PromptFieldState extends State<_PromptField> {
  final _inputKey = GlobalKey<MuseloInputState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputKey.currentState?.focus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MuseloInput(
      key: _inputKey,
      controller: widget.controller,
      autoFocus: true,
      size: 15,
      height: scaleSizeH(36),
      maxLength: widget.maxLength,
      keyboardType: widget.keyboardType,
      clearBtn: true,
      placeholder: widget.placeholder,
      placeholderColor: theme.tokens.labelTertiary,
      backgroundColor: theme.tokens.inputFill,
      borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10))),
      padding: EdgeInsets.symmetric(horizontal: MuseloSpace.sm + 2),
      returnKeyType: TextInputAction.done,
      onSubmitEditing: (_) => dismissIosOverlay(context, 1),
    );
  }
}
