import 'package:flutter/scheduler.dart';

import '../../../../../../core/common.dart';
import '../../components/setting_switch.dart';

class IsShowAlbumName extends SettingSwitch {
  const IsShowAlbumName({super.key}) : super('list.isShowAlbumName', 'setting_list_show_album_name', onChange: _update);

  static void _update(bool value) {
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      updateSetting({'list.isShowAlbumName': value});
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}
