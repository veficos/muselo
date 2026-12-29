import 'package:flutter/material.dart';

import '../../../../lang/i18n.dart';
import '../../../../theme/theme.dart';
import '../../button.dart';
import '../../text.dart';
import '../../../../theme/tokens/tokens.dart';

/// 路径选择器底栏：「取消」，以及仅在选择目录模式（[dirOnly]）下出现的「确定」。
class ChoosePathFooter extends StatelessWidget {
  final VoidCallback onConfirm;
  final VoidCallback onHide;
  final bool dirOnly;
  const ChoosePathFooter({super.key, required this.onConfirm, required this.onHide, required this.dirOnly});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    Widget btn(String text, VoidCallback onPress) => Expanded(
          child: MuseloButton(
            onPress: onPress,
            padding: EdgeInsets.symmetric(vertical: 16),
            alignment: Alignment.center,
            child: MuseloText(text, color: theme.tokens.accent),
          ),
        );
    return Container(
      decoration: BoxDecoration(color: theme.tokens.background, border: Border(top: BorderSide(color: theme.tokens.separator, width: 0.5))),
      child: Row(children: [
        btn(context.t('cancel'), onHide),
        if (dirOnly) btn(context.t('confirm'), onConfirm),
      ]),
    );
  }
}
