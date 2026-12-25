import 'package:flutter/scheduler.dart';

import '../../../../../../core/common.dart';
import '../../components/setting_switch.dart';

/// 列表行显示歌曲时长。语言键 'setting_list_show interval' 中的空格是原有拼写，不要改。
class IsShowInterval extends SettingSwitch {
  const IsShowInterval({super.key}) : super('list.isShowInterval', 'setting_list_show interval', onChange: _update);

  // 推迟到下一帧再写入，不在点击回调里同步触发列表重建。
  static void _update(bool value) {
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      updateSetting({'list.isShowInterval': value});
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}
