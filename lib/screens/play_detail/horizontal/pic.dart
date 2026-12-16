import 'package:flutter/widgets.dart';

import '../../../config/global_data.dart';
import '../../../store/common/hook.dart';
import '../../../utils/hooks/use_window_size.dart';
import '../components/pic_state.dart';
import 'components/header.dart';
import 'constant.dart';
import 'more_btn/btn.dart';

class Pic extends StatelessWidget {
  final String componentId;
  const Pic({super.key, required this.componentId});

  @override
  Widget build(BuildContext context) {
    return WindowSizeBuilder(
      builder: (context, winSize) => StatusbarHeightBuilder(
        builder: (context, statusBarHeight) {
          final a = (winSize.width * 0.45 - marginLeft - btnWidth) * 0.76;
          final b = (winSize.height - statusBarHeight - headerHeight) * 0.62;
          var imgWidth = a < b ? a : b;
          imgWidth -= imgWidth * (muselo.fontSize - 1) * 0.3;
          if (imgWidth < 0) imgWidth = 0;
          var contentHeight = (winSize.height - statusBarHeight - headerHeight) * 0.66;
          contentHeight -= contentHeight * (muselo.fontSize - 1) * 0.2;
          if (contentHeight < 0) contentHeight = 0;
          return ClipRect(
            child: SizedBox(
              height: contentHeight,
              child: Center(
                child: OverflowBox(
                  maxHeight: double.infinity,
                  child: PlayDetailPic(componentId: componentId, imgWidth: imgWidth),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
