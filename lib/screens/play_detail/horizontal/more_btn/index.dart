import 'package:flutter/widgets.dart';

import '../../../../utils/pixel_ratio.dart';
import '../../components/btn_actions.dart' as actions;
import 'btn.dart' show Btn, btnWidth;
import 'timeout_exit_btn.dart';

class MoreBtn extends StatelessWidget {
  const MoreBtn({super.key});
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final buttonHeight = btnWidth + scaleSizeH(5);
        final availableGap = (constraints.maxHeight - buttonHeight * 4) / 3;
        final gapHeight = availableGap.clamp(0.0, scaleSizeW(16));
        final gap = SizedBox(height: gapHeight);
        final buttons = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const TimeoutExitBtn(),
            gap,
            const actions.MusicAddBtn(btn: Btn.build_),
            gap,
            const actions.PlayModeBtn(btn: Btn.build_),
            gap,
            const actions.PlayQueueBtn(btn: Btn.build_),
          ],
        );
        return SizedBox(
          width: btnWidth,
          child: constraints.maxHeight < buttonHeight * 4
              ? SingleChildScrollView(child: buttons)
              : Center(child: buttons),
        );
      },
    );
  }
}
