import 'package:flutter/widgets.dart';

import '../../../../core/common.dart';
import '../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../../store/common/state.dart';
import '../../../../utils/hooks/index.dart';
import 'horizontal/index.dart';
import 'vertical/index.dart';

export 'main.dart' show SettingScreenIds;

/// 设置页入口：按横竖屏选择 [Horizontal] 或 [Vertical] 布局。
class Setting extends StatelessWidget {
  const Setting({super.key});

  /// PC：设置页的返回键回到上一个侧边栏页面。
  /// 手机上设置是一个标签页：iOS 标签之间平级，返回只在层级内后退、不切换标签，因此设置首页的系统返回与其他标签一样交给系统。
  bool _handleBack() {
    if (!isDesktopPlatform) return false;
    if (commonState.componentIds.length == 1 && commonState.navActiveId == 'nav_setting') {
      setNavActiveId(commonState.lastNavActiveId);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return BackHandler(
      onBack: _handleBack,
      child: HorizontalModeBuilder(
        builder: (context, isHorizontalMode) => isHorizontalMode ? const Horizontal() : const Vertical(),
      ),
    );
  }
}
