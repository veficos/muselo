import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../core/common.dart';
import '../../../../../../desktop/tray.dart';
import '../../../../../../desktop/window.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../utils/platform_features.dart';
import '../../components/check_box_item.dart';
import '../../components/section.dart';
import '../../components/sub_title.dart';

/// 桌面版「点关闭按钮时」：最小化（macOS 为隐藏窗口）继续在后台播放，或退出应用。
/// 配置为空时按平台习惯决定（见 [DesktopWindow.closeMinimizes]），这里勾选的是实际生效的那一项。
class CloseAction extends StatelessWidget with SettingSubSection {
  const CloseAction({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<dynamic>(
      settingKey: 'desktop.closeAction',
      builder: (context, _) {
        final minimizes = DesktopWindow.closeMinimizes;
        // 有托盘图标时（Windows、带托盘宿主的 Linux）最小化即藏到托盘
        final hideKey = isMacOSPlatform
            ? 'setting_basic_close_action_hide'
            : DesktopTray.instance.available
            ? 'setting_basic_close_action_tray'
            : 'setting_basic_close_action_minimize';
        final options = [
          (true, hideKey),
          (false, 'setting_basic_close_action_exit'),
        ];
        return SubTitle(
          title: context.t('setting_basic_close_action'),
          footer: context.t(minimizes
              ? '${hideKey}_tip'
              : 'setting_basic_close_action_exit_tip'),
          children: [
            IosRowDivided(children: [
              for (final (value, label) in options)
                CheckBoxItem(
                  key: ValueKey(value),
                  check: minimizes == value,
                  label: context.t(label),
                  onChange: (_) => updateSetting({'desktop.closeAction': value ? 'minimize' : 'exit'}),
                  need: true,
                ),
            ]),
          ],
        );
      },
    );
  }
}
