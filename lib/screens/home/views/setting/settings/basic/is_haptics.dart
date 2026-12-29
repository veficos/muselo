import '../../components/setting_switch.dart';

/// 触感反馈总开关（`common.haptics`）：关闭后 IosHaptics 不再发出任何触感。
/// 桌面没有触感马达，所以入口只在手机上显示（见 basic/index.dart）。
class IsHaptics extends SettingSwitch {
  const IsHaptics({super.key}) : super('common.haptics', 'setting_basic_haptics');
}
