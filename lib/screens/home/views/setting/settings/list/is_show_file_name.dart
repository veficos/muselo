import 'package:flutter/scheduler.dart';

import '../../../../../../core/common.dart';
import '../../../../../../desktop/song_table.dart' show showFileNameSettingKey;
import '../../components/setting_switch.dart';

/// 显示文件名：PC 为歌曲表格的「文件名」列（与表头菜单里的同一项），手机在歌手名后面。只有本地与网盘歌曲有文件名。
class IsShowFileName extends SettingFooterSwitch {
  const IsShowFileName({super.key})
      : super(showFileNameSettingKey, 'setting_list_show_file_name', helpDescKey: 'setting_list_show_file_name_tip', onChange: _update);

  static void _update(bool value) {
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      updateSetting({showFileNameSettingKey: value});
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}
