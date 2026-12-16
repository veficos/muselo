import 'package:flutter/scheduler.dart';

import '../../../../../../core/common.dart';
import '../../components/setting_switch.dart';

class IsShowInterval extends SettingSwitch {
  const IsShowInterval({super.key}) : super('list.isShowInterval', 'setting_list_show interval', onChange: _update);

  static void _update(bool value) {
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      updateSetting({'list.isShowInterval': value});
    });
    SchedulerBinding.instance.scheduleFrame();
  }
}
