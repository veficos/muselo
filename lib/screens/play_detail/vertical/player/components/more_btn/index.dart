import 'package:flutter/widgets.dart';

import '../../../../../../components/player/route_picker.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';

import '../../../../../../utils/platform_features.dart';

import '../../../../components/btn_actions.dart' as actions;
import 'btn.dart';

class MoreBtn extends StatelessWidget {
  const MoreBtn({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, crossAxisAlignment: CrossAxisAlignment.center, children: [
          if (supportsDesktopLyric) const actions.DesktopLyricBtn(btn: Btn.build_),
          // iOS：音频输出（AirPlay）选择，占用桌面歌词（仅 Android）的位置
          if (supportsRoutePicker) RoutePickerButton(color: context.theme.tokens.labelSecondary, activeColor: context.theme.tokens.accent),
          const actions.MusicAddBtn(btn: Btn.build_),
          const actions.PlayModeBtn(btn: Btn.build_),
          const actions.CommentBtn(btn: Btn.build_),
          const actions.PlayQueueBtn(btn: Btn.build_),
        ]),
      );
}
