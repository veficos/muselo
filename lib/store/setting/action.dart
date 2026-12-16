import '../../config/setting.dart' as config;
import '../../event/state_event.dart';
import 'state.dart';

void updateSetting(Map<String, dynamic> newSetting) {
  final result = config.updateSetting(newSetting);
  settingState.setting = result.setting;
  stateEvent.configUpdated(result.updatedSettingKeys, result.updatedSetting);
}
