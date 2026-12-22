import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/theme_engine/registry.dart';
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

  test('theme scripts live in plugins/theme-source: drop-ins load, edits reload, deletes remove', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final tmp = await Directory.systemTemp.createTemp('muselo_theme_plugins_');
    addTearDown(() async {
      resetPluginFoldersForTest();
      await tmp.delete(recursive: true);
    });
    await databaseFactoryFfi.setDatabasesPath('${tmp.path}/db');
    await initPluginFolders(root: '${tmp.path}/plugins');
    final green = File('assets/themes/green.js').readAsStringSync().replaceFirst(' * @id green', ' * @id my_green');
    final file = File('${pluginFolderPath(PluginKind.theme)}/mine.js')..writeAsStringSync(green.replaceFirst(' * @name 翠绿', ' * @name 我的绿'));
    var r = await syncThemeFiles();
    expect(r.added, ['ext_my_green']);
    expect(importedThemeScripts.single.file, 'theme-source/mine.js');
    expect(importedThemeScripts.single.meta.names[''], '我的绿');
    expect((await syncThemeFiles()).isEmpty, isTrue);

    file.writeAsStringSync(green.replaceFirst(' * @name 翠绿', ' * @name 改过的绿'));
    r = await syncThemeFiles();
    expect(r.changed, ['ext_my_green']);
    expect(importedThemeScripts.single.meta.names[''], '改过的绿');

    file.deleteSync();
    r = await syncThemeFiles();
    expect(r.removed, ['ext_my_green']);
    expect(importedThemeScripts, isEmpty);
  }, skip: skipJs);

  test('parses localized names, description and tags from the header', () {
    final meta = parseThemeMeta('''/**
 * @name 晴空
 * @name:en-us Clear Sky
 * @id clear_sky
 * @version 1.2.0
 * @author Someone
 * @description 浅色主题
 * @description:en-us Light theme
 */
muselo.defineTheme({ render() { return { palette: { 'c-primary': '#000' } } } })
''');
    expect(meta.names, {'': '晴空', 'en-us': 'Clear Sky'});
    expect(meta.descriptions, {'': '浅色主题', 'en-us': 'Light theme'});
    expect(meta.id, 'clear_sky');
    expect(meta.version, '1.2.0');
    expect(meta.author, 'Someone');
  });

  test('a script without a leading block comment has no metadata', () {
    final meta = parseThemeMeta("const x = 1\n/** @name Late */");
    expect(meta.names, isEmpty);
    expect(meta.id, isNull);
  });

  test('every built-in theme script declares an id matching its file and all three names', () {
    final ids = (jsonDecode(File('assets/themes/index.json').readAsStringSync()) as List).cast<String>();
    expect(ids, contains(defaultLightThemeId));
    expect(ids, contains(defaultDarkThemeId));
    for (final id in ids) {
      final meta = parseThemeMeta(File('assets/themes/$id.js').readAsStringSync());
      expect(meta.id, id, reason: id);
      expect(meta.names.keys, containsAll(['', 'zh-tw', 'en-us']), reason: id);
      expect(meta.descriptions.keys, containsAll(['', 'zh-tw', 'en-us']), reason: id);
    }
  });

  test('legacy custom themes become scripts that keep their colours and name', () {
    final script = legacyThemeScript({
      'id': 'custom_1',
      'name': 'My */ theme\nline',
      'isDark': true,
      'config': {
        'themeColors': {'c-primary': 'rgb(1, 2, 3)'},
        'extInfo': {'c-app-background': 'var(c-primary)', 'bg-image': 'custom_1.png'},
      },
    });
    final meta = parseThemeMeta(script);
    // The name is sanitised so it cannot close the header comment early.
    expect(meta.names[''], 'My    theme line');
    expect(script, contains("appearance: 'dark'"));
    expect(script, contains('"c-primary":"rgb(1, 2, 3)"'));
    expect(script, contains("'file:' + image"));
  });
}
