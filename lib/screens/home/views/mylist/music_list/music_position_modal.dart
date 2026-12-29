import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_text_prompt.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../config/legacy_values.dart';
import 'list_menu.dart';

/// 「调整位置」弹框：用 iOS 文字输入弹框（showIosTextPrompt）输入一个数字。
/// 本组件不渲染内容，通过 [MusicPositionModalState.show] 触发。
class MusicPositionModal extends StatefulWidget {
  final void Function(MusicSelectInfo info, num position) onUpdatePosition;
  const MusicPositionModal({super.key, required this.onUpdatePosition});
  @override
  State<MusicPositionModal> createState() => MusicPositionModalState();
}

/// 解析输入开头的正整数；以非数字或 0 开头视为无效，返回 null。
num? _parsePosition(String text) {
  final m = RegExp(r'^[1-9]\d*').firstMatch(legacyTrim(text));
  return m == null ? null : legacyHermesDecimalDigits(m.group(0)!);
}

class MusicPositionModalState extends State<MusicPositionModal> {
  /// 弹框输入目标位置（从 1 开始），确认后以 0 起始下标回调 [MusicPositionModal.onUpdatePosition]；取消则什么也不做。
  Future<void> show(MusicSelectInfo info) async {
    final title = info.selectedList.isNotEmpty
        ? i18n.t('change_position_music_multi_title', {'num': info.selectedList.length})
        : i18n.t('change_position_music_title', {'name': info.musicInfo['name']});
    // 文字弹框不支持就地校验：输入无效时带着原因和原输入重新弹出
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
