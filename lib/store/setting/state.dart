import '../../config/default_setting.dart';

/// 内存中的当前设置（单例 [settingState]），初始为默认设置；应通过 updateSetting 修改以便广播事件。
class SettingState {
  Map<String, dynamic> setting = {...defaultSetting};
}

final settingState = SettingState();
