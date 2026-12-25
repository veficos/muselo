import 'package:flutter/widgets.dart';

import '../../../components/common/status_bar.dart';
import '../../../components/glass/glass.dart';
import '../../../components/ios/ios_theme.dart';
import '../../../lang/i18n.dart';
import '../../../store/common/hook.dart';
import '../../../store/setting/hook.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/tools.dart' as tools;

/// 首页顶部：默认只占出状态栏高度；开启「显示返回按钮」设置时，在右侧放一个退出应用的按钮。
class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return MuseloStatusBar(
      child: StatusbarHeightBuilder(
        builder: (context, statusBarHeight) => SettingValueBuilder<bool>(
          settingKey: 'common.showBackBtn',
          builder: (context, showBackBtn) {
            if (!showBackBtn) return SizedBox(height: statusBarHeight);
            return Container(
              height: IosMetrics.navBar + statusBarHeight,
              padding: EdgeInsetsDirectional.only(top: statusBarHeight, end: MuseloSpace.sm),
              alignment: AlignmentDirectional.centerEnd,
              child: GlassIconButton(
                'home',
                size: 36,
                iconSize: 15,
                semanticLabel: context.t('back_home'),
                onPress: tools.exitApp,
              ),
            );
          },
        ),
      ),
    );
  }
}
