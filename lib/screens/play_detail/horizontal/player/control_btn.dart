import 'package:flutter/widgets.dart';

import '../../../../config/global_data.dart';
import '../../../../core/player/player.dart';
import '../../../../store/player/hook.dart';
import '../constant.dart';
import '../more_btn/btn.dart';
import '../../components/ctrl_btn.dart';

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
