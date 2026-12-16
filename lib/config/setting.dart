import '../plugins/storage.dart';
import '../store/setting/state.dart';
import '../utils/tools.dart';
import '../utils/legacy_object_property.dart' show legacyObjectEntries;
import '../utils/legacy_undefined.dart' show LegacyUndefined, legacyNullish;
import 'constant.dart';
import 'default_setting.dart';
import 'migrate.dart';
import 'legacy_values.dart';
import 'migrate_setting.dart';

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

bool _checkPrimitiveType(dynamic val) =>
    val == null || val is String || val is bool || val is num;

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

MergeSettingResult updateSetting([
  dynamic setting,
  bool isInit = false,
]) {
  final originSetting = isInit ? {...defaultSetting} : settingState.setting;
  final result = _mergeSetting(originSetting, setting);
  result.setting['version'] = defaultSetting['version'];
  return result;
}

Future<MergeSettingResult> initSetting() async {
  dynamic setting = await getData<dynamic>(StorageDataPrefix.setting);

  if (legacyTruthy(setting)) {
    setting = migrateSetting(setting);
  } else {
    final config = await getData<dynamic>(StorageDataPrefixOld.setting);
    if (!legacyNullish(config)) {
      setting = migrateOldSetting(Map<String, dynamic>.fromEntries(
        legacyObjectEntries(config),
      ));
      try {
        await migrateListData();
        await migrateMetaData();
      } catch (err, s) {
        tipDialog(
          title: '数据迁移失败 (Failed to migrate data)',
          message: '请截图并在 GitHub 反馈。为了防止数据丢失，应用将停止运行。错误信息：\n$err\n$s',
          btnText: 'Exit',
          bgClose: false,
        ).then((_) => exitApp());
        rethrow;
      }
      await removeData(StorageDataPrefixOld.setting);
    }
  }

  final updatedSetting = updateSetting(setting, true);
  saveData(StorageDataPrefix.setting, updatedSetting.setting);
  return updatedSetting;
}
