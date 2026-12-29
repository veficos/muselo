import 'package:flutter/widgets.dart';

import '../../../store/common/hook.dart';
import '../../../utils/hooks/use_window_size.dart';
import '../components/pic_state.dart';
import 'components/header.dart';

/// 竖屏封面页：边长取窗口宽度的 80% 与可用高度一半中的较小者。
class Pic extends StatelessWidget {
  final String componentId;
  const Pic({super.key, required this.componentId});

  @override
  Widget build(BuildContext context) {
    return WindowSizeBuilder(
      builder: (context, winSize) => StatusbarHeightBuilder(
        builder: (context, statusBarHeight) {
          var imgWidth = winSize.width * 0.8;
          final h = (winSize.height - statusBarHeight - headerHeight) * 0.5;
          if (h < imgWidth) imgWidth = h;
          if (imgWidth < 0) imgWidth = 0;
          return Center(child: PlayDetailPic(componentId: componentId, imgWidth: imgWidth));
        },
      ),
    );
  }
}
