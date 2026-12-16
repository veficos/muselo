import 'package:flutter/widgets.dart';

import '../../../../../../components/common/dialog.dart';
import '../../../../../../components/common/input.dart';
import '../../../../../../components/common/text.dart';
import '../../../../../../components/glass/glass.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/frame.dart';
import '../../../../../../utils/dislike_manage.dart' show trimDislikeRules;
import '../../../../../../theme/tokens/tokens.dart';

class _RuleInput extends StatefulWidget {
  const _RuleInput({super.key});
  @override
  State<_RuleInput> createState() => _RuleInputState();
}

class _RuleInputState extends State<_RuleInput> {
  final _controller = TextEditingController();
  final _inputKey = GlobalKey<MuseloInputState>();

  String getText() => trimDislikeRules(_controller.text);
  void setText(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return LayoutBuilder(
      builder: (context, constraints) => MuseloInput(
        key: _inputKey,
        controller: _controller,
        multiline: true,
        textAlignVertical: TextAlignVertical.top,
        placeholder: context.t('setting_dislike_list_input_tip'),
        size: 13,
        minWidth: scaleSizeW(290),
        height: constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : scaleSizeH(100),
        padding: EdgeInsetsDirectional.only(
          start: scaleSizeW(5),
          top: scaleSizeH(5),
          bottom: scaleSizeH(5),
        ),
        backgroundColor: theme.tokens.inputFill,
      ),
    );
  }
}

class DislikeEditModal extends StatefulWidget {
  final void Function(String rules) onSave;
  const DislikeEditModal({super.key, required this.onSave});
  @override
  State<DislikeEditModal> createState() => DislikeEditModalState();
}

class DislikeEditModalState extends State<DislikeEditModal> {
  final _dialogKey = GlobalKey<MuseloDialogState>();
  final _inputKey = GlobalKey<_RuleInputState>();
  bool _visible = false;

  void _handleShow(String rules) {
    _dialogKey.currentState?.setVisible(true);
    requestAnimationFrameWhenMounted(_inputKey, () {
      _inputKey.currentState?.setText(rules.isNotEmpty ? '$rules\n' : rules);
    });
  }

  void show(String rules) {
    if (_visible) {
      _handleShow(rules);
    } else {
      setState(() => _visible = true);
      requestAnimationFrameWhenMounted(_dialogKey, () => _handleShow(rules));
    }
  }

  void _handleCancel() {
    _dialogKey.currentState?.setVisible(false);
  }

  void _handleConfirm() {
    final rules = _inputKey.currentState?.getText() ?? '';
    _handleCancel();
    widget.onSave(rules);
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return MuseloDialog(
      key: _dialogKey,
      title: context.t('setting__other_dislike_list'),
      heightFactor: 0.8,
      bgHide: false,
      child: Builder(
        builder: (context) {
          final theme = context.theme;
          // 底部一对玻璃胶囊按钮：取消为普通玻璃，确定用主题强调色着色。
          Widget btn(String text, VoidCallback onPress, {bool primary = false}) => Expanded(
            child: Padding(
              padding: EdgeInsetsDirectional.only(end: scaleSizeW(15)),
              child: GlassPillButton(
                text,
                primary: primary,
                expand: true,
                height: MuseloSize.ptCompactButton + 6,
                onPress: onPress,
              ),
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: scaleSizeW(15),
                    end: scaleSizeW(15),
                    top: scaleSizeH(15),
                    bottom: scaleSizeH(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 3, child: _RuleInput(key: _inputKey)),
                      Expanded(
                        flex: 2,
                        child: Padding(
                          padding: EdgeInsets.only(top: MuseloSpace.sm),
                          child: SingleChildScrollView(
                            child: MuseloText(
                              context.t('setting_dislike_list_tips'),
                              size: MuseloType.ptLabel,
                              color: theme.tokens.labelSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsetsDirectional.only(
                  bottom: scaleSizeH(15),
                  start: scaleSizeW(15),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    btn(context.t('cancel'), _handleCancel),
                    btn(context.t('confirm'), _handleConfirm, primary: true),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
