import 'package:flutter/widgets.dart';

import '../../../../../../components/desktop_lyric_enable.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../components/check_box_item.dart';

/// 「启用桌面歌词」开关；开启流程（含权限申请）交给 [DesktopLyricEnable] 处理。
class IsShowLyric extends StatefulWidget {
  const IsShowLyric({super.key});
  @override
  State<IsShowLyric> createState() => _IsShowLyricState();
}

class _IsShowLyricState extends State<IsShowLyric> {
  final _desktopLyricEnableKey = GlobalKey<DesktopLyricEnableState>();

  void _handleChangeEnableDesktopLyric(bool isEnable) {
    _desktopLyricEnableKey.currentState?.setEnabled(isEnable);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: scaleSizeH(5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        SettingValueBuilder<bool>(
          settingKey: 'desktopLyric.enable',
          builder: (context, isEnable) =>
              CheckBoxItem(check: isEnable, onChange: _handleChangeEnableDesktopLyric, label: context.t('setting_lyric_desktop_enable')),
        ),
        DesktopLyricEnable(key: _desktopLyricEnableKey),
      ]),
    );
  }
}
