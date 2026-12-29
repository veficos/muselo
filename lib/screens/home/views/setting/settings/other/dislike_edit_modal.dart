import 'package:flutter/widgets.dart';

import '../../../../../../components/common/form_sheet.dart';
import '../../../../../../components/common/input.dart';
import '../../../../../../components/common/text.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/dislike_manage.dart' show trimDislikeRules;
import '../../../../../../utils/frame.dart';

/// 编辑「不喜欢的歌曲」规则：与其他表单一样用 [MuseloFormSheet]（标题栏「取消」/「保存」），
/// 输入框、字号与颜色全部取当前主题令牌。保存时先整理规则文本再回调 [onSave]。
class DislikeEditModal extends StatefulWidget {
  final void Function(String rules) onSave;
  const DislikeEditModal({super.key, required this.onSave});
  @override
  State<DislikeEditModal> createState() => DislikeEditModalState();
}

class DislikeEditModalState extends State<DislikeEditModal> {
  final _sheetKey = GlobalKey<MuseloFormSheetState>();
  final _controller = TextEditingController();
  bool _visible = false;

  void _setText(String rules) {
    final text = rules.isNotEmpty ? '$rules\n' : rules;
    _controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  /// 打开编辑表单并填入现有规则（非空时末尾补一个换行，方便直接续写）；首次调用时才挂载 sheet。
  void show(String rules) {
    _setText(rules);
    if (_visible) {
      _sheetKey.currentState?.setVisible(true);
    } else {
      setState(() => _visible = true);
      requestAnimationFrameWhenMounted(_sheetKey, () => _sheetKey.currentState?.setVisible(true));
    }
  }

  void _handleConfirm() {
    final rules = trimDislikeRules(_controller.text);
    _sheetKey.currentState?.setVisible(false);
    widget.onSave(rules);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final theme = context.theme;
    final media = MediaQuery.of(context);
      // 输入区约占可用高度的一半，规则说明在下方随内容滚动
    final inputHeight = (media.size.height * 0.42).clamp(160.0, 420.0);
    return MuseloFormSheet(
      key: _sheetKey,
      title: context.t('setting__other_dislike_list'),
      confirmText: context.t('setting_dislike_list_save'),
      onConfirm: _handleConfirm,
      // 已有输入：只能点「取消」放弃，避免下拉误关丢掉修改
      bgHide: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(IosMetrics.rowInset, MuseloSpace.sm, IosMetrics.rowInset, MuseloSpace.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          MuseloInput(
            controller: _controller,
            multiline: true,
            textAlignVertical: TextAlignVertical.top,
            placeholder: context.t('setting_dislike_list_input_tip'),
            height: inputHeight,
            backgroundColor: theme.tokens.inputFill,
          ),
          Padding(
            padding: EdgeInsets.only(top: MuseloSpace.md),
            child: MuseloText(
              context.t('setting_dislike_list_tips'),
              size: MuseloType.ptLabel,
              color: theme.tokens.labelSecondary,
            ),
          ),
        ]),
      ),
    );
  }
}
