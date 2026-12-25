import 'package:flutter/widgets.dart';

import '../../../../components/glass/glass.dart';
import '../../../../utils/pixel_ratio.dart';
import 'components/control_btn.dart';
import 'components/more_btn/index.dart';
import 'components/play_info.dart';
import '../../../../theme/tokens/tokens.dart';

/// 竖屏底部的玻璃播放面板：进度信息、播放控制与功能按钮行。
class Player extends StatelessWidget {
  const Player({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: MuseloSpace.md, end: MuseloSpace.md, bottom: MuseloSpace.md, top: scaleSizeH(5)),
          child: GlassSurface(
            radius: scaleSizeW(32),
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: scaleSizeW(14), end: scaleSizeW(14), top: MuseloSpace.md, bottom: scaleSizeH(10)),
              child: const Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                PlayInfo(),
                ControlBtn(),
                MoreBtn(),
              ]),
            ),
          ),
        ),
      );
}
