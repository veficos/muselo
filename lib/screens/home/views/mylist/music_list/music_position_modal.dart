import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_text_prompt.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../config/legacy_values.dart';
import 'list_menu.dart';

/// 「调整位置」：只输入一个数字，用 iOS 的文字输入弹框（showIosTextPrompt），
/// 不再用底部 sheet + 两个并排胶囊按钮。保留 [MusicPositionModalState.show] 的调用方式。
class MusicPositionModal extends StatefulWidget {
  final void Function(MusicSelectInfo info, num position) onUpdatePosition;
  const MusicPositionModal({super.key, required this.onUpdatePosition});
  @override
  State<MusicPositionModal> createState() => MusicPositionModalState();
}

/// 取输入开头的正整数（与原来的校验一致：前导非数字或 0 视为无效）。
num? _parsePosition(String text) {
  final m = RegExp(r'^[1-9]\d*').firstMatch(legacyTrim(text));
  return m == null ? null : legacyHermesDecimalDigits(m.group(0)!);
}

class MusicPositionModalState extends State<MusicPositionModal> {
  Future<void> show(MusicSelectInfo info) async {
    final title = info.selectedList.isNotEmpty
        ? i18n.t('change_position_music_multi_title', {'num': info.selectedList.length})
        : i18n.t('change_position_music_title', {'name': info.musicInfo['name']});
    // 输入无效时重新弹出输入框，并在正文里说明原因（弹框不支持就地校验）
    var error = '';
    var initial = '';
    while (mounted) {
      final text = await showIosTextPrompt(
        context: context,
        title: title,
        message: error,
        initialText: initial,
        placeholder: i18n.t('change_position_tip'),
        keyboardType: TextInputType.number,
      );
      if (text == null) return;
      final position = _parsePosition(text);
      if (position != null) {
        widget.onUpdatePosition(info, position - 1);
        return;
      }
      error = i18n.t('input_error');
      initial = text;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
