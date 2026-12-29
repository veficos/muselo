import 'package:flutter/widgets.dart';

import '../../../../utils/pixel_ratio.dart';
import '../../components/btn_actions.dart' as actions;
import 'btn.dart' show Btn, btnWidth;
import 'timeout_exit_btn.dart';

/// 横屏封面左侧的竖排功能按钮：定时停止、添加到歌单、播放模式、播放队列，开启均衡器时再加均衡器。
/// 按可用高度均分间距（最大 16），放不下时改为可滚动。
class MoreBtn extends StatelessWidget {
  const MoreBtn({super.key});
  @override
  Widget build(BuildContext context) {
    return actions.EqualizerVisibility(builder: (context, equalizer) => LayoutBuilder(
      builder: (context, constraints) {
        // 按钮个数必须与下方 Column 中的按钮一致，用于计算间距。
        final count = equalizer ? 5 : 4;
        final buttonHeight = btnWidth + scaleSizeH(5);
        final availableGap = (constraints.maxHeight - buttonHeight * count) / (count - 1);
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
            if (equalizer) ...[gap, const actions.EqualizerBtn(btn: Btn.build_)],
          ],
        );
        return SizedBox(
          width: btnWidth,
          child: constraints.maxHeight < buttonHeight * count
              ? SingleChildScrollView(child: buttons)
              : Center(child: buttons),
        );
      },
    ));
  }
}
