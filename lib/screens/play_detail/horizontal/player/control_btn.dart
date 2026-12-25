import 'package:flutter/widgets.dart';

import '../../../../config/global_data.dart';
import '../../../../core/player/player.dart';
import '../../../../store/player/hook.dart';
import '../constant.dart';
import '../more_btn/btn.dart';
import '../../components/ctrl_btn.dart';

/// 横屏播放控制：上一首 / 播放暂停 / 下一首。按钮尺寸随可用空间与系统字号缩放，但不小于竖排按钮的 1.1 倍。
class ControlBtn extends StatelessWidget {
  const ControlBtn({super.key});

  @override
  Widget build(BuildContext context) {
    final minSize = btnWidth * 1.1;
    return LayoutBuilder(builder: (context, c) {
      final height = c.maxHeight.isFinite ? c.maxHeight : 0.0;
      final width = c.maxWidth.isFinite ? c.maxWidth : 0.0;
      final a = height * 0.65;
      final b = (width - marginLeft) * 0.52 * 0.3;
      var size = (a < b ? a : b) * muselo.fontSize;
      if (size < minSize) size = minSize;
      final gap = SizedBox(width: size * 0.5);
      return Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
        PlayDetailCtrlBtn(icon: 'prevMusic', size: size, onPress: () => playPrev()),
        gap,
        IsPlayBuilder(builder: (context, isPlay) => PlayDetailCtrlBtn(icon: isPlay ? 'pause' : 'play', size: size, primary: true, onPress: togglePlay)),
        gap,
        PlayDetailCtrlBtn(icon: 'nextMusic', size: size, onPress: () => playNext()),
      ]);
    });
  }
}
