import '../../config/setting.dart' as config;
import '../../event/state_event.dart';
import 'state.dart';

/// 合并更新设置并广播 configUpdated（附带实际变化的键与值）。
/// 不在 default_setting.dart 中声明的键会被合并逻辑丢弃，新增设置项必须先在那里加默认值。
void updateSetting(Map<String, dynamic> newSetting) {
  final result = config.updateSetting(newSetting);
  settingState.setting = result.setting;
  stateEvent.configUpdated(result.updatedSettingKeys, result.updatedSetting);
}
