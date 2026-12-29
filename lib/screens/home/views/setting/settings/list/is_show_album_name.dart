import 'package:flutter/scheduler.dart';

import '../../../../../../core/common.dart';
import '../../components/setting_switch.dart';

/// 列表行显示专辑名。
class IsShowAlbumName extends SettingSwitch {
  const IsShowAlbumName({super.key}) : super('list.isShowAlbumName', 'setting_list_show_album_name', onChange: _update);

  // 推迟到下一帧再写入，不在点击回调里同步触发列表重建。
  static void _update(bool value) {
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      updateSetting({'list.isShowAlbumName': value});
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}
