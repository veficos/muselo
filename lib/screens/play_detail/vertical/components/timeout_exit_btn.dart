import 'package:flutter/widgets.dart';

import '../../../../theme/theme.dart';
import '../../components/btn_actions.dart' as actions;
import 'btn.dart';
import '../../../../theme/tokens/tokens.dart';

/// 竖屏页头中的定时停止按钮，使用竖屏配色。
class TimeoutExitBtn extends StatelessWidget {
  const TimeoutExitBtn({super.key});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return actions.TimeoutExitBtn(btn: Btn.build_, activeColor: theme.tokens.accent, color: theme.tokens.label);
  }
}
