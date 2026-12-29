import '../plugins/storage.dart';
import '../store/setting/state.dart';
import '../utils/legacy_object_property.dart' show legacyObjectEntries;
import '../utils/legacy_undefined.dart' show LegacyUndefined;
import 'constant.dart';
import 'default_setting.dart';
import 'legacy_values.dart';

/// 设置合并结果：合并后的完整设置、实际发生变化的键及其新值。
class MergeSettingResult {
  final Map<String, dynamic> setting;
  final List<String> updatedSettingKeys;
  final Map<String, dynamic> updatedSetting;
  MergeSettingResult(
    this.setting,
    this.updatedSettingKeys,
    this.updatedSetting,
  );
}

/// 设置值只接受原始类型（null、字符串、布尔、数字）；对象等复杂值在合并时被忽略。
bool _checkPrimitiveType(dynamic val) =>
    val == null || val is String || val is bool || val is num;

/// 把 [targetSetting] 中的值合并进 [originSetting] 的副本，复刻旧版 JS 实现的行为：
///
/// * 只接受 [originSetting] 中已存在的键，未知键一律丢弃（因此新设置项必须先在 defaultSetting 中声明）；
/// * 只接受原始类型的值；按 JS 宽松相等判断，值未变化的键不计入更新；
/// * 沿用旧实现按键数较少的一方遍历；origin 键更多时，还会跳过 origin 中值为 undefined 的键。
MergeSettingResult _mergeSetting(
  Map<String, dynamic> originSetting,
  dynamic targetSetting,
) {
  final originSettingCopy = {...originSetting};
  final updatedSettingKeys = <String>[];
  final updatedSetting = <String, dynamic>{};

  if (legacyTruthy(targetSetting)) {
    final targetProperties = Map<String, dynamic>.fromEntries(
      legacyObjectEntries(targetSetting),
    );
    final originSettingKeys = originSettingCopy.keys.toList();
    final targetSettingKeys = targetProperties.keys.toList();
    if (originSettingKeys.length > targetSettingKeys.length) {
      for (final key in targetSettingKeys) {
        final targetValue = targetProperties[key];
        final isPrimitive = _checkPrimitiveType(targetValue);
        if (!isPrimitive ||
            legacyPrimitiveEqual(targetValue, originSettingCopy[key]) ||
            !originSettingCopy.containsKey(key) ||
            originSettingCopy[key] is LegacyUndefined) {
          continue;
        }
        updatedSettingKeys.add(key);
        updatedSetting[key] = targetValue;
        originSettingCopy[key] = targetValue;
      }
    } else {
      for (final key in originSettingKeys) {
        if (!targetProperties.containsKey(key)) continue;
        final targetValue = targetProperties[key];
        final isPrimitive = _checkPrimitiveType(targetValue);
        if (!isPrimitive ||
            legacyPrimitiveEqual(targetValue, originSettingCopy[key])) {
          continue;
        }
        updatedSettingKeys.add(key);
        updatedSetting[key] = targetValue;
        originSettingCopy[key] = targetValue;
      }
    }
  }
  return MergeSettingResult(
    originSettingCopy,
    updatedSettingKeys,
    updatedSetting,
  );
}

/// 合并并返回新的设置（不写入存储，也不修改 settingState）。
///
/// [isInit] 为 true 时以 defaultSetting 为基础（用于启动时载入已存设置），否则以当前 settingState.setting 为基础。
/// 结果中的 `version` 总是被设为当前默认版本。
MergeSettingResult updateSetting([
  dynamic setting,
  bool isInit = false,
]) {
  final originSetting = isInit ? {...defaultSetting} : settingState.setting;
  final result = _mergeSetting(originSetting, setting);
  result.setting['version'] = defaultSetting['version'];
  return result;
}

/// 启动时从存储读取设置，与默认值合并后立即写回存储，并返回合并结果。
Future<MergeSettingResult> initSetting() async {
  dynamic setting = await getData<dynamic>(StorageDataPrefix.setting);

  setting = setting is Map ? Map<String, dynamic>.from(setting) : null;

  final updatedSetting = updateSetting(setting, true);
  saveData(StorageDataPrefix.setting, updatedSetting.setting);
  return updatedSetting;
}
