import '../../config/legacy_values.dart' show legacyTruthy;
import 'package:flutter/widgets.dart';

import '../../components/page_content.dart';
import '../../config/constant.dart';
import '../../core/common.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../store/setting/state.dart';
import '../../utils/hooks/index.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import 'desktop/index.dart';
import 'horizontal/index.dart';
import 'vertical/index.dart';

class Home extends StatefulWidget {
  final String componentId;
  const Home({super.key, required this.componentId});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  @override
  void initState() {
    super.initState();
    setComponentId(ComponentIds.home, widget.componentId);
    if (legacyTruthy(settingState.setting['player.startupPushPlayDetailScreen'])) {
      navigations.pushPlayDetailScreen(widget.componentId, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageContent(
      bottomSafeArea: false,
      // 桌面版窗口够宽时用侧边栏布局，窄窗口回退手机竖屏布局。
      child: HorizontalModeBuilder(
        builder: (context, isHorizontalMode) => isHorizontalMode
            ? (isDesktopPlatform ? const DesktopHome() : const Horizontal())
            : const Vertical(),
      ),
    );
  }
}
