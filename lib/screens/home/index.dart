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

/// 首页路由：按平台和屏幕方向选择桌面、横屏或竖屏布局。
///
/// 开启「启动时打开播放详情」设置时，首次创建后立即推入播放详情页。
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
      // 桌面版的侧边栏和播放控制在窗口外壳里（desktop/shell），首页只放内容。
      child: isDesktopPlatform ? const DesktopHome() : HorizontalModeBuilder(
        builder: (context, isHorizontalMode) => isHorizontalMode
            ? const Horizontal()
            : const Vertical(),
      ),
    );
  }
}
