import 'package:flutter/widgets.dart';

import '../../../../core/common.dart';
import '../../../../store/common/state.dart';
import '../../../../utils/hooks/index.dart';
import 'horizontal/index.dart';
import 'vertical/index.dart';

export 'main.dart' show SettingScreenIds;

class Setting extends StatelessWidget {
  const Setting({super.key});

  bool _handleBack() {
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
