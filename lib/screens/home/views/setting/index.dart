import 'package:flutter/widgets.dart';

import '../../../../core/common.dart';
import '../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../../store/common/state.dart';
import '../../../../utils/hooks/index.dart';
import 'horizontal/index.dart';
import 'vertical/index.dart';

export 'main.dart' show SettingScreenIds;

class Setting extends StatelessWidget {
  const Setting({super.key});

  /// PC：设置页的返回回到上一个侧边栏页面。手机上设置是标签页：iOS 的标签之间是平级的，
  /// 返回只在层级里后退、不切换标签，所以设置首页的系统返回与其它标签一样交给系统。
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
