import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../config/constant.dart' show ComponentIds;
import '../../../../../../config/global_data.dart';
import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../store/common/state.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../utils/log.dart' show setLogEnabled;

/// 关于 › 诊断：「记录所有日志」总开关（默认关闭）。开启后记录应用、同步与音乐源日志，并显示「查看日志」；
/// 关闭后不再记录，已有日志一并清除，入口也随之隐藏。
class Log extends StatelessWidget {
  const Log({super.key});

  // 同时开关应用日志、同步日志与音乐源（用户 API）日志。
  static void _setEnabled(bool enabled) {
    updateSetting({'common.isEnableLog': enabled});
    setLogEnabled(enabled);
    muselo.isEnableSyncLog = enabled;
    muselo.isEnableUserApiLog = enabled;
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      settingKey: 'common.isEnableLog',
      builder: (context, enabled) => IosSection(
        header: context.t('setting_about_diagnostics'),
        footer: context.t('setting_about_diagnostics_tip'),
        children: [
          IosSwitchRow(title: context.t('setting_other_log_all'), value: enabled, onChanged: _setEnabled),
          if (enabled)
            IosRow(
              title: context.t('setting_other_log_btn_show'),
              chevron: true,
              // 全屏日志页：分级筛选、复制全部、下载为文件、清空
              onTap: () => navigations.pushLogViewerScreen(commonState.componentIds[ComponentIds.home]),
            ),
        ],
      ),
    );
  }
}
