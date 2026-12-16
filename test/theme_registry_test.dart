import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/theme_engine/registry.dart';

void main() {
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
