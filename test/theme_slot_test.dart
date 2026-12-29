import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/config/default_setting.dart';
import 'package:muselo/core/theme_engine/registry.dart';
import 'package:muselo/store/setting/state.dart';
import 'package:muselo/theme/themes/index.dart';
import 'package:muselo/utils/plugin_folders.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show sqfliteFfiInit, databaseFactoryFfi;

bool _quickJsAvailable() {
  try {
    DynamicLibrary.open(Platform.isLinux ? 'libquickjs_c_bridge_plugin.so' : 'quickjs_c_bridge_plugin.dll');
    return true;
  } catch (_) {
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skipJs = _quickJsAvailable() ? false : 'QuickJS native library not found (set LD_LIBRARY_PATH to the Linux bundle lib dir)';

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final tmp = await Directory.systemTemp.createTemp('muselo_theme_slot_');
    addTearDown(() async {
      resetPluginFoldersForTest();
      await tmp.delete(recursive: true);
    });
    await databaseFactoryFfi.setDatabasesPath('${tmp.path}/db');
    await initPluginFolders(root: '${tmp.path}/plugins');
  });

  setUp(() => settingState.setting = {...defaultSetting});

  test('Always Dark with a light theme stored in the dark slot falls back to the default dark theme', () async {
    settingState.setting = {...defaultSetting, 'theme.mode': 'dark', 'theme.darkId': 'muselo_white'};
    final theme = await getTheme();
    expect(theme['id'], defaultDarkThemeId);
    expect(theme['isDark'], isTrue);
    expect(settingState.setting['theme.darkId'], defaultDarkThemeId);
  }, skip: skipJs);

  test('Always Light with a dark theme stored in the light slot falls back to the default light theme', () async {
    settingState.setting = {...defaultSetting, 'theme.mode': 'light', 'theme.lightId': 'black'};
    final theme = await getTheme();
    expect(theme['id'], defaultLightThemeId);
    expect(theme['isDark'], isFalse);
    expect(settingState.setting['theme.lightId'], defaultLightThemeId);
  }, skip: skipJs);

  test('saved options that break the dark theme render with the default options instead', () async {
    settingState.setting = {...defaultSetting, 'theme.mode': 'dark'};
    await setThemeOptionValues(defaultDarkThemeId, {'accent': 'not a color', 'surfaceOpacity': 'oops'});
    addTearDown(() => setThemeOptionValues(defaultDarkThemeId, const {}));
    final theme = await getTheme();
    expect(theme['id'], defaultDarkThemeId);
    expect(theme['isDark'], isTrue);
  }, skip: skipJs);

  test('a valid dark slot theme is kept', () async {
    settingState.setting = {...defaultSetting, 'theme.mode': 'dark', 'theme.darkId': 'black'};
    final theme = await getTheme();
    expect(theme['id'], 'black');
    expect(theme['isDark'], isTrue);
    expect(settingState.setting['theme.darkId'], 'black');
  }, skip: skipJs);
}
