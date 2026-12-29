import 'package:flutter/widgets.dart';

import '../../../../../config/global_data.dart';
import '../../../../../core/player/player.dart';
import '../../../../../store/player/hook.dart';
import '../../../../../utils/hooks/use_window_size.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'more_btn/btn.dart';
import '../../../components/ctrl_btn.dart';

/// 竖屏播放控制：上一首 / 播放暂停 / 下一首。
/// 按钮尺寸随窗口宽度与系统字号缩放，限制在功能按钮的 1.2–1.6 倍之间，且不超过窗口高度的 11%。
class ControlBtn extends StatelessWidget {
  const ControlBtn({super.key});

  @override
  Widget build(BuildContext context) {
    final maxSize = btnWidth * 1.6;
    final minSize = btnWidth * 1.2;
    return WindowSizeBuilder(builder: (context, winSize) {
      final maxHeight = (winSize.height * 0.11) > minSize ? winSize.height * 0.11 : minSize;
      var size = winSize.width * 0.33 * muselo.fontSize * 0.4;
      if (size < minSize) size = minSize;
      if (size > maxSize) size = maxSize;
      if (size > maxHeight) size = maxHeight;
      final padV = scaleSizeH(22);
      final contentHeight = size + padV * 2;
      return SizedBox(
        height: contentHeight < maxHeight ? contentHeight : maxHeight,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: winSize.width * 0.04),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, crossAxisAlignment: CrossAxisAlignment.center, children: [
            PlayDetailCtrlBtn(icon: 'prevMusic', size: size, onPress: () => playPrev()),
            IsPlayBuilder(builder: (context, isPlay) => PlayDetailCtrlBtn(icon: isPlay ? 'pause' : 'play', size: size, primary: true, onPress: togglePlay)),
            PlayDetailCtrlBtn(icon: 'nextMusic', size: size, onPress: () => playNext()),
          ]),
        ),
      );
    });
  }
}
