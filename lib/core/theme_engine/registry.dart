import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../lang/i18n.dart';
import '../../utils/data.dart' as data;
import '../../utils/log.dart' as logger;
import '../../utils/request.dart';
import 'engine.dart';

/// 外观主题注册表：内置主题脚本（assets/themes）、导入的主题脚本、各主题的选项取值与缓存。
///
/// 主题脚本自身只描述「怎样由选项算出主题数据」；本文件负责把脚本、用户选项和运行环境
/// 交给 [runThemeJobs]，并缓存 describe（按脚本哈希）与 render（按脚本、选项、深浅色与语言）结果。

const builtinThemeIndexAsset = 'assets/themes/index.json';
const defaultLightThemeId = 'muselo_white';
const defaultDarkThemeId = 'muselo_dark';
const maxThemeScriptLength = 1000000;
const maxImportedThemes = 50;

/// 导入主题的 id 前缀，避免与内置主题撞名。
const importedThemeIdPrefix = 'ext_';

class ThemeException implements Exception {
  final String message;
  const ThemeException(this.message);
  @override
  String toString() => message;
}

// ------------------------------------------------------------------ meta

/// 脚本头部注释里的元数据：@name、@name:zh-tw、@id、@version、@author、@description（@homepage 等其他标签不读取）。
class ThemeMeta {
  final Map<String, String> names;
  final Map<String, String> descriptions;
  final String? id;
  final String? version;
  final String? author;
  const ThemeMeta({this.names = const {}, this.descriptions = const {}, this.id, this.version, this.author});

  String get name => localizedText(names);
  String get description => localizedText(descriptions);
}

final _headerRxp = RegExp(r'^\s*/\*\*?([\s\S]*?)\*/');
final _tagRxp = RegExp(r'^@([A-Za-z]+)(?::([A-Za-z]{2}(?:-[A-Za-z]{2})?))?\s+(.+)$');

ThemeMeta parseThemeMeta(String script) {
  final m = _headerRxp.firstMatch(script);
  if (m == null) return const ThemeMeta();
  final names = <String, String>{};
  final descriptions = <String, String>{};
  final tags = <String, String>{};
  for (var line in m.group(1)!.split('\n')) {
    line = line.trim().replaceFirst(RegExp(r'^\*\s?'), '').trim();
    final t = _tagRxp.firstMatch(line);
    if (t == null) continue;
    final key = t.group(1)!.toLowerCase();
    final locale = (t.group(2) ?? '').toLowerCase();
    final value = t.group(3)!.trim();
    switch (key) {
      case 'name':
        names[locale] = value.length > 40 ? value.substring(0, 40) : value;
      case 'description':
        descriptions[locale] = value.length > 200 ? value.substring(0, 200) : value;
      default:
        if (locale.isEmpty) tags[key] = value.length > 120 ? value.substring(0, 120) : value;
    }
  }
  return ThemeMeta(
    names: names,
    descriptions: descriptions,
    id: tags['id'],
    version: tags['version'],
    author: tags['author'],
  );
}

String get _localeKey => i18n.locale.replaceAll('_', '-');

/// 取多语言文本：当前语言 → 无语言标记 → 简体中文 → 英文 → 任意一个。
String localizedText(Object? value) {
  if (value == null) return '';
  if (value is String) return value;
  if (value is Map) {
    for (final k in [_localeKey, '', 'zh-cn', 'en-us']) {
      final v = value[k];
      if (v is String && v.isNotEmpty) return v;
    }
    for (final v in value.values) {
      if (v is String && v.isNotEmpty) return v;
    }
  }
  return value.toString();
}

// ------------------------------------------------------------------ models

class ThemeScript {
  final String id;
  final bool builtin;
  final String script;
  final String hash;
  final ThemeMeta meta;
  final String? sourceUrl;
  final int? addedAt;
  final int? updatedAt;
  ThemeScript({required this.id, required this.builtin, required this.script, this.sourceUrl, this.addedAt, this.updatedAt})
    : hash = sha1.convert(utf8.encode(script)).toString(),
      meta = parseThemeMeta(script);

  String get name => meta.name.isEmpty ? id : meta.name;

  Map<String, dynamic> toJson() => {
    'id': id,
    'script': script,
    if (sourceUrl != null) 'sourceUrl': sourceUrl,
    if (addedAt != null) 'addedAt': addedAt,
    if (updatedAt != null) 'updatedAt': updatedAt,
  };
}

/// describe 的结果：适用的深浅色与选项定义。
class ThemeDescriptor {
  /// light / dark / both。
  final String appearance;
  final List<Map<String, dynamic>> options;
  const ThemeDescriptor(this.appearance, this.options);

  factory ThemeDescriptor.fromJson(Map<String, dynamic> json) => ThemeDescriptor(
    json['appearance']?.toString() ?? 'light',
    [for (final o in (json['options'] as List? ?? const [])) (o as Map).cast<String, dynamic>()],
  );

  bool supports(bool dark) => appearance == 'both' || (appearance == 'dark') == dark;

  /// 选项默认值。
  Map<String, dynamic> get defaults => {for (final o in options) o['key'] as String: o['default']};
}

/// 主题列表里的一项：脚本、描述与预览（按请求的深浅色渲染）。
class ThemeEntry {
  final ThemeScript script;
  final ThemeDescriptor? descriptor;
  final Map<String, dynamic>? preview;
  final String? error;
  const ThemeEntry(this.script, this.descriptor, this.preview, this.error);
}

// ------------------------------------------------------------------ state

/// 主题脚本、选项或缓存发生变化时递增，界面据此刷新。
final themeRegistryRevision = ValueNotifier<int>(0);

List<ThemeScript> _builtin = const [];
List<ThemeScript> _imported = const [];
Map<String, Map<String, dynamic>> _options = {};

/// sha → describe 结果（持久化）。
final Map<String, Map<String, dynamic>> _describeCache = {};

/// sha → describe 失败原因（仅本次运行）。
final Map<String, String> _describeErrors = {};

/// render 结果：内存里按完整键缓存，另把每侧当前主题的结果持久化以便冷启动。
final Map<String, Map<String, dynamic>> _renderMemo = {};
Map<String, dynamic> _persistedRenders = {};

Future<void>? _initFuture;

void _bump() => themeRegistryRevision.value++;

Future<void> initThemeRegistry() => _initFuture ??= _init();

Future<void> _init() async {
  final ids = (jsonDecode(await rootBundle.loadString(builtinThemeIndexAsset)) as List).cast<String>();
  _builtin = [
    for (final id in ids) ThemeScript(id: id, builtin: true, script: await rootBundle.loadString('assets/themes/$id.js')),
  ];
  final stored = await data.getAppearanceThemes();
  _imported = [
    for (final t in stored)
      if (t['id'] is String && t['script'] is String)
        ThemeScript(
          id: t['id'] as String,
          builtin: false,
          script: t['script'] as String,
          sourceUrl: t['sourceUrl'] as String?,
          addedAt: (t['addedAt'] as num?)?.toInt(),
          updatedAt: (t['updatedAt'] as num?)?.toInt(),
        ),
  ];
  _options = {
    for (final e in (await data.getAppearanceOptions()).entries)
      if (e.value is Map) e.key: (e.value as Map).cast<String, dynamic>(),
  };
  final cache = await data.getAppearanceCache();
  final describe = cache['describe'];
  if (describe is Map) {
    for (final e in describe.entries) {
      if (e.value is Map) _describeCache[e.key.toString()] = (e.value as Map).cast<String, dynamic>();
    }
  }
  final renders = cache['render'];
  if (renders is Map) _persistedRenders = renders.cast<String, dynamic>();
  await _migrateLegacyUserThemes();
}

Future<void> _saveCache() {
  final live = {for (final s in allThemeScripts) s.hash};
  _describeCache.removeWhere((k, _) => !live.contains(k));
  return data.saveAppearanceCache({'describe': _describeCache, 'render': _persistedRenders});
}

List<ThemeScript> get importedThemeScripts => _imported;
List<ThemeScript> get allThemeScripts => [..._builtin, ..._imported];

ThemeScript? findThemeScript(String? id) {
  if (id == null || id.isEmpty) return null;
  for (final s in _builtin) {
    if (s.id == id) return s;
  }
  for (final s in _imported) {
    if (s.id == id) return s;
  }
  return null;
}

// ------------------------------------------------------------------ describe

ThemeDescriptor? cachedThemeDescriptor(ThemeScript s) {
  final json = _describeCache[s.hash];
  return json == null ? null : ThemeDescriptor.fromJson(json);
}

String? themeDescribeError(ThemeScript s) => _describeErrors[s.hash];

/// 为尚未描述过的脚本批量执行 describe。
Future<void> describeThemes(Iterable<ThemeScript> scripts) async {
  final pending = [
    for (final s in scripts)
      if (!_describeCache.containsKey(s.hash) && !_describeErrors.containsKey(s.hash)) s,
  ];
  if (pending.isEmpty) return;
  final results = await runThemeJobs([for (final s in pending) ThemeJob.describe(s.script)]);
  for (var i = 0; i < pending.length; i++) {
    final r = results[i];
    if (r.ok) {
      _describeCache[pending[i].hash] = r.data!;
    } else {
      _describeErrors[pending[i].hash] = r.error!;
      logger.log.warn('theme describe failed: ${pending[i].id}: ${r.error}');
    }
  }
  await _saveCache();
}

Future<ThemeDescriptor?> describeTheme(ThemeScript s) async {
  await describeThemes([s]);
  return cachedThemeDescriptor(s);
}

// ------------------------------------------------------------------ options

Map<String, dynamic> themeOptionValues(String id) => Map.of(_options[id] ?? const {});

Future<void> setThemeOptionValues(String id, Map<String, dynamic> values) async {
  if (values.isEmpty) {
    _options.remove(id);
  } else {
    _options[id] = Map.of(values);
  }
  await data.saveAppearanceOptions(_options);
  _bump();
}

// ------------------------------------------------------------------ render

/// 主题脚本 ctx.platform：android、ios、windows、linux（macOS 按桌面给 macos）。
/// 只认 android / ios 的旧脚本走自己的默认分支，照常渲染。
String get _platform => Platform.isIOS
    ? 'ios'
    : Platform.isWindows
        ? 'windows'
        : Platform.isLinux
            ? 'linux'
            : Platform.isMacOS
                ? 'macos'
                : 'android';

Map<String, dynamic> _renderContext(bool dark, Map<String, dynamic> options) => {
  'dark': dark,
  'options': options,
  'platform': _platform,
  'locale': _localeKey,
};

String _renderKey(ThemeScript s, bool dark, Map<String, dynamic> options) {
  final sorted = Map.fromEntries(options.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  return '${s.hash}|${dark ? 'd' : 'l'}|${jsonEncode(sorted)}|$_platform|$_localeKey';
}

void _memo(String key, Map<String, dynamic> value) {
  if (_renderMemo.length > 80) _renderMemo.remove(_renderMemo.keys.first);
  _renderMemo[key] = value;
}

/// 浅色 / 深色槽位上次应用的主题渲染结果（冷启动缓存），用于外观模式卡片的缩略图；没有时为 null。
Map<String, dynamic>? slotRenderPreview(bool dark) {
  final p = _persistedRenders[dark ? 'dark' : 'light'];
  return p is Map && p['result'] is Map ? (p['result'] as Map).cast<String, dynamic>() : null;
}

/// 渲染主题；[options] 为空时用保存的选项。[persistAs] 给出时把结果写入冷启动缓存（light / dark）。
/// 失败抛出 [ThemeException]。
Future<Map<String, dynamic>> renderTheme(
  ThemeScript s, {
  required bool dark,
  Map<String, dynamic>? options,
  String? persistAs,
}) async {
  final values = options ?? themeOptionValues(s.id);
  final key = _renderKey(s, dark, values);
  var result = _renderMemo[key];
  if (result == null && persistAs != null) {
    final p = _persistedRenders[persistAs];
    if (p is Map && p['key'] == key && p['result'] is Map) result = (p['result'] as Map).cast<String, dynamic>();
  }
  if (result == null) {
    final r = (await runThemeJobs([ThemeJob.render(s.script, _renderContext(dark, values))])).single;
    if (!r.ok) throw ThemeException(r.error!);
    result = r.data!;
  }
  _memo(key, result);
  if (persistAs != null) {
    final p = _persistedRenders[persistAs];
    if (p is! Map || p['key'] != key) {
      _persistedRenders[persistAs] = {'key': key, 'id': s.id, 'result': result};
      unawaited(_saveCache());
    }
  }
  return result;
}

/// 列出适用于 [dark] 一侧的全部主题，并批量渲染预览（使用各自保存的选项）。
Future<List<ThemeEntry>> loadThemeEntries({required bool dark}) async {
  final scripts = allThemeScripts;
  await describeThemes(scripts);
  final targets = <ThemeScript>[];
  final jobs = <ThemeJob>[];
  for (final s in scripts) {
    final d = cachedThemeDescriptor(s);
    if (d == null || !d.supports(dark)) continue;
    final key = _renderKey(s, dark, themeOptionValues(s.id));
    if (_renderMemo.containsKey(key)) continue;
    targets.add(s);
    jobs.add(ThemeJob.render(s.script, _renderContext(dark, themeOptionValues(s.id))));
  }
  final errors = <String, String>{};
  final results = await runThemeJobs(jobs);
  for (var i = 0; i < targets.length; i++) {
    final r = results[i];
    if (r.ok) {
      _memo(_renderKey(targets[i], dark, themeOptionValues(targets[i].id)), r.data!);
    } else {
      errors[targets[i].id] = r.error!;
    }
  }
  final out = <ThemeEntry>[];
  for (final s in scripts) {
    final d = cachedThemeDescriptor(s);
    if (d == null) {
      out.add(ThemeEntry(s, null, null, themeDescribeError(s) ?? 'Unknown error'));
    } else if (d.supports(dark)) {
      out.add(ThemeEntry(s, d, _renderMemo[_renderKey(s, dark, themeOptionValues(s.id))], errors[s.id]));
    }
  }
  return out;
}

// ------------------------------------------------------------------ import

String _importedId(ThemeMeta meta, String script) {
  final raw = (meta.id ?? '').trim();
  final base = raw.isNotEmpty
      ? raw.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')
      : sha1.convert(utf8.encode('${meta.names['']}|${meta.author}')).toString().substring(0, 12);
  return '$importedThemeIdPrefix$base';
}

/// 校验并导入主题脚本；同 id 的已导入主题会被原地更新（保留选项）。返回导入后的脚本。
Future<ThemeScript> importThemeScript(String script, {String? sourceUrl}) async {
  await initThemeRegistry();
  final text = script.replaceFirst('﻿', '');
  if (text.trim().isEmpty) throw ThemeException(i18n.t('theme_import_err_empty'));
  if (text.length > maxThemeScriptLength) throw ThemeException(i18n.t('theme_import_err_too_large'));
  final meta = parseThemeMeta(text);
  if (meta.names.isEmpty) throw ThemeException(i18n.t('theme_import_err_no_name'));
  final probe = ThemeScript(id: '_probe', builtin: false, script: text);
  final results = await runThemeJobs([ThemeJob.describe(text)]);
  if (!results.single.ok) throw ThemeException(results.single.error!);
  final descriptor = ThemeDescriptor.fromJson(results.single.data!);
  // 用默认选项试渲染一次，确认脚本能产出主题。
  final render = await runThemeJobs([
    ThemeJob.render(text, _renderContext(descriptor.appearance == 'dark', const {})),
  ]);
  if (!render.single.ok) throw ThemeException(render.single.error!);
  _describeCache[probe.hash] = results.single.data!;

  final id = _importedId(meta, text);
  final now = DateTime.now().millisecondsSinceEpoch;
  final prev = _imported.where((s) => s.id == id).firstOrNull;
  if (prev == null && _imported.length >= maxImportedThemes) {
    throw ThemeException(i18n.t('theme_import_err_too_many', {'max': maxImportedThemes}));
  }
  final next = ThemeScript(
    id: id,
    builtin: false,
    script: text,
    sourceUrl: sourceUrl ?? prev?.sourceUrl,
    addedAt: prev?.addedAt ?? now,
    updatedAt: now,
  );
  _imported = [
    for (final s in _imported)
      if (s.id != id) s,
    next,
  ];
  await data.saveAppearanceThemes([for (final s in _imported) s.toJson()]);
  await _saveCache();
  _bump();
  return next;
}

/// 下载并导入主题脚本。
Future<ThemeScript> importThemeFromUrl(String url) async {
  final u = url.trim();
  if (!RegExp(r'^https?://\S+$').hasMatch(u)) throw ThemeException(i18n.t('theme_import_err_url'));
  final resp = await httpFetch(u, RequestOptions(timeout: 30000)).promise;
  if (!resp.ok) throw ThemeException('HTTP ${resp.statusCode}');
  final body = resp.body;
  final text = body is String ? body : (resp.rawBody.isNotEmpty ? resp.rawBody : '');
  return importThemeScript(text, sourceUrl: u);
}

/// 从导入来源重新下载；脚本没变时返回 null。
Future<ThemeScript?> updateThemeFromSource(String id) async {
  final s = _imported.where((t) => t.id == id).firstOrNull;
  final url = s?.sourceUrl;
  if (s == null || url == null) return null;
  final resp = await httpFetch(url, RequestOptions(timeout: 30000)).promise;
  if (!resp.ok) throw ThemeException('HTTP ${resp.statusCode}');
  final body = resp.body;
  final text = (body is String ? body : resp.rawBody).replaceFirst('﻿', '');
  if (sha1.convert(utf8.encode(text)).toString() == s.hash) return null;
  // 新版本若声明了不同的 @id，会作为另一个主题导入，旧的保留，选中的主题不会突然消失。
  return importThemeScript(text, sourceUrl: url);
}

Future<void> removeThemeScript(String id) async {
  _imported = [
    for (final s in _imported)
      if (s.id != id) s,
  ];
  _options.remove(id);
  _persistedRenders.removeWhere((_, v) => v is Map && v['id'] == id);
  await data.saveAppearanceThemes([for (final s in _imported) s.toJson()]);
  await data.saveAppearanceOptions(_options);
  await _saveCache();
  _bump();
}

// ------------------------------------------------------------------ legacy

/// 旧版（LX）自定义主题是纯数据；首次运行时改写成等价的主题脚本，保留原 id。
Future<void> _migrateLegacyUserThemes() async {
  final legacy = await data.getUserTheme();
  if (legacy.isEmpty) return;
  final known = {for (final s in allThemeScripts) s.id};
  final added = <ThemeScript>[];
  for (final t in legacy) {
    final id = t['id']?.toString() ?? '';
    final config = t['config'];
    if (id.isEmpty || known.contains(id) || config is! Map) continue;
    added.add(ThemeScript(id: id, builtin: false, script: legacyThemeScript(t), addedAt: DateTime.now().millisecondsSinceEpoch));
  }
  if (added.isNotEmpty) {
    _imported = [..._imported, ...added];
    await data.saveAppearanceThemes([for (final s in _imported) s.toJson()]);
  }
  await data.saveUserTheme(const []);
}

@visibleForTesting
String legacyThemeScript(Map<String, dynamic> theme) {
  final name = (theme['name']?.toString() ?? theme['id'].toString()).replaceAll(RegExp(r'[\r\n*/]'), ' ');
  final dark = theme['isDark'] == true;
  final config = jsonEncode(theme['config']);
  return '''/**
 * @name $name
 * @version 1.0.0
 * @description 由旧版自定义主题迁移
 */

const LEGACY = $config

const ref = (palette, v) => {
  const m = /^var\\((.+)\\)\$/.exec(v || '')
  return m ? palette[m[1]] : v
}

muselo.defineTheme({
  appearance: '${dark ? 'dark' : 'light'}',
  options: [muselo.options.typography(), muselo.options.buttons()],
  render(ctx) {
    const palette = LEGACY.themeColors
    const ext = LEGACY.extInfo || {}
    const image = ext['bg-image'] || ''
    return {
      dark: ${dark ? 'true' : 'false'},
      palette,
      background: {
        app: ref(palette, ext['c-app-background']),
        main: ref(palette, ext['c-main-background']),
        image: !image ? null : /^https?:/.test(image) ? image : 'file:' + image,
        position: ext['bg-image-position'],
        size: ext['bg-image-size'],
      },
      badges: {
        primary: ref(palette, ext['c-badge-primary']),
        secondary: ref(palette, ext['c-badge-secondary']),
        tertiary: ref(palette, ext['c-badge-tertiary']),
      },
      typography: muselo.typography.fromOptions(ctx.options),
      buttons: muselo.buttons.fromOptions(ctx.options),
    }
  },
})
''';
}
