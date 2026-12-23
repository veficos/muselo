import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../lang/i18n.dart';
import '../../utils/data.dart' as data;
import '../../utils/log.dart' as logger;
import '../../utils/plugin_folders.dart';
import '../../utils/request.dart';
import '../music_repo.dart' show excludeRepoScript;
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

  /// 导入主题的脚本文件（相对插件根目录，如 `theme-source/ext_foo.js`）；内置主题为 null。
  final String? file;

  /// 文件大小与修改时间，扫描时据此判断文件是否被改过。
  final String? stamp;

  /// 来自音乐仓库 `theme/<目录>` 时的仓库 id 与目录名；手动导入为 null。
  final String? repo;
  final String? repoDir;
  ThemeScript({
    required this.id,
    required this.builtin,
    required this.script,
    this.sourceUrl,
    this.addedAt,
    this.updatedAt,
    this.file,
    this.stamp,
    this.repo,
    this.repoDir,
  }) : hash = sha1.convert(utf8.encode(script)).toString(),
       meta = parseThemeMeta(script);

  String get name => meta.name.isEmpty ? id : meta.name;

  /// 只存元数据；脚本正文在 [file] 里。
  Map<String, dynamic> toJson() => {
    'id': id,
    if (file != null) 'file': file,
    'fileHash': hash,
    if (stamp != null) 'fileStamp': stamp,
    if (sourceUrl != null) 'sourceUrl': sourceUrl,
    if (addedAt != null) 'addedAt': addedAt,
    if (updatedAt != null) 'updatedAt': updatedAt,
    if (repo != null) 'repo': repo,
    if (repoDir != null) 'repoDir': repoDir,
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
  final imported = <ThemeScript>[];
  var migrated = false;
  for (final t in stored) {
    final id = t['id'];
    if (id is! String) continue;
    String? rel = t['file'] is String ? t['file'] as String : null;
    String? text;
    if (rel == null && t['script'] is String) {
      // 旧版把脚本存在数据库里：搬进主题脚本文件夹。
      if (!pluginFoldersReady) continue;
      text = t['script'] as String;
      rel = newPluginRel(PluginKind.theme, id, taken: {for (final s in imported) ?s.file});
      await writePluginFile(rel, text);
      migrated = true;
    } else if (rel != null && pluginFoldersReady) {
      text = await readPluginFile(rel);
      // 文件被删掉：主题随之移除。
      if (text == null) migrated = true;
    }
    if (rel == null || text == null) continue;
    imported.add(ThemeScript(
      id: id,
      builtin: false,
      script: text,
      sourceUrl: t['sourceUrl'] as String?,
      addedAt: (t['addedAt'] as num?)?.toInt(),
      updatedAt: (t['updatedAt'] as num?)?.toInt(),
      file: rel,
      stamp: await _stampOf(rel),
      repo: t['repo'] as String?,
      repoDir: t['repoDir'] as String?,
    ));
  }
  _imported = imported;
  if (migrated) await _saveImported();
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

Future<String?> _stampOf(String rel) async {
  try {
    final st = await pluginFileOf(rel).stat();
    return '${st.size}:${st.modified.millisecondsSinceEpoch}';
  } catch (_) {
    return null;
  }
}

Future<void> _saveImported() => data.saveAppearanceThemes([for (final s in _imported) s.toJson()]);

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
  // describe 并用默认选项试渲染一次，确认脚本能产出主题。
  _describeCache[sha1.convert(utf8.encode(text)).toString()] = await _validate(text);

  final id = _importedId(meta, text);
  final prev = _imported.where((s) => s.id == id).firstOrNull;
  if (prev == null && _imported.length >= maxImportedThemes) {
    throw ThemeException(i18n.t('theme_import_err_too_many', {'max': maxImportedThemes}));
  }
  final rel = prev?.file ?? newPluginRel(PluginKind.theme, id, taken: {for (final s in _imported) ?s.file});
  return whilePluginWriting(rel, () async {
    await writePluginFile(rel, text);
    return _register(id, text, rel, prev: prev, sourceUrl: sourceUrl);
  });
}

/// 把已写好的脚本文件 [rel] 登记为主题 [id]（替换同 id 的旧记录）。
Future<ThemeScript> _register(
  String id,
  String text,
  String rel, {
  ThemeScript? prev,
  String? sourceUrl,
  String? repo,
  String? repoDir,
}) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final next = ThemeScript(
    id: id,
    builtin: false,
    script: text,
    sourceUrl: sourceUrl ?? prev?.sourceUrl,
    addedAt: prev?.addedAt ?? now,
    updatedAt: now,
    file: rel,
    stamp: await _stampOf(rel),
    repo: repo,
    repoDir: repoDir,
  );
  _imported = [
    for (final s in _imported)
      if (s.id != id) s,
    next,
  ];
  await _saveImported();
  await _saveCache();
  _bump();
  return next;
}

/// 校验脚本：能 describe，并能用默认选项渲染出主题。返回 describe 结果。
Future<Map<String, dynamic>> _validate(String text) async {
  final results = await runThemeJobs([ThemeJob.describe(text)]);
  if (!results.single.ok) throw ThemeException(results.single.error!);
  final descriptor = ThemeDescriptor.fromJson(results.single.data!);
  final render = await runThemeJobs([
    ThemeJob.render(text, _renderContext(descriptor.appearance == 'dark', const {})),
  ]);
  if (!render.single.ok) throw ThemeException(render.single.error!);
  return results.single.data!;
}

/// 主题脚本文件夹同步的结果。
class ThemeFileSync {
  final added = <String>[];
  final changed = <String>[];
  final removed = <String>[];
  bool get isEmpty => added.isEmpty && changed.isEmpty && removed.isEmpty;
}

/// 校验失败、已经记过日志的文件（路径+内容哈希），同一内容不再重试。
final _rejectedThemeFiles = <String>{};

/// 让导入主题与 `Plugins/theme-source` 文件夹一致：文件被删的主题移除，被改过的重新载入，
/// 新放入的 .js 经 describe 与试渲染校验后加为主题（id 为 ext_ 加脚本 @id，与已有主题重复时跳过）。
Future<ThemeFileSync> syncThemeFiles() async {
  final result = ThemeFileSync();
  if (!pluginFoldersReady) return result;
  await initThemeRegistry();
  final files = {for (final f in await listPluginFiles(PluginKind.theme)) f.rel: f};
  var dirty = false;
  final kept = <ThemeScript>[];
  for (final s in _imported) {
    final rel = s.file;
    if (rel != null && !files.containsKey(rel) && !pendingPluginWrites.contains(rel)) {
      result.removed.add(s.id);
      // 删掉了仓库主题的文件：之后同步不再导入该目录。
      if (s.repo != null && s.repoDir != null) unawaited(excludeRepoScript(s.repo!, 'theme/${s.repoDir}'));
      _options.remove(s.id);
      _persistedRenders.removeWhere((_, v) => v is Map && v['id'] == s.id);
      dirty = true;
      continue;
    }
    if (rel == null || pendingPluginWrites.contains(rel)) {
      kept.add(s);
      continue;
    }
    final stamp = await _stampOf(rel);
    if (stamp == null || stamp == s.stamp) {
      kept.add(s);
      continue;
    }
    final text = await readPluginFile(rel);
    if (text == null) {
      kept.add(s);
      continue;
    }
    final next = ThemeScript(
      id: s.id,
      builtin: false,
      script: text,
      sourceUrl: s.sourceUrl,
      addedAt: s.addedAt,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      file: rel,
      stamp: stamp,
      repo: s.repo,
      repoDir: s.repoDir,
    );
    kept.add(next);
    dirty = true;
    if (next.hash != s.hash) result.changed.add(s.id);
  }
  _imported = kept;
  final known = {for (final s in _imported) ?s.file};
  for (final f in files.values) {
    if (known.contains(f.rel) || pendingPluginWrites.contains(f.rel)) continue;
    final text = await readPluginFile(f.rel);
    if (text == null || text.trim().isEmpty) continue;
    final key = '${f.rel}#${sha1.convert(utf8.encode(text))}';
    if (_rejectedThemeFiles.contains(key)) continue;
    try {
      if (text.length > maxThemeScriptLength) throw ThemeException(i18n.t('theme_import_err_too_large'));
      final meta = parseThemeMeta(text);
      if (meta.names.isEmpty) throw ThemeException(i18n.t('theme_import_err_no_name'));
      final id = _importedId(meta, text);
      if (_imported.any((s) => s.id == id)) throw ThemeException('duplicate theme id $id');
      if (_imported.length >= maxImportedThemes) throw ThemeException('too many themes');
      final describe = await _validate(text);
      _describeCache[sha1.convert(utf8.encode(text)).toString()] = describe;
      await _register(id, text, f.rel);
      result.added.add(id);
    } catch (e) {
      _rejectedThemeFiles.add(key);
      logger.log.warn('theme plugin ${f.rel} skipped: $e');
    }
  }
  if (dirty) {
    await _saveImported();
    await data.saveAppearanceOptions(_options);
    await _saveCache();
  }
  if (!result.isEmpty) _bump();
  return result;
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
  final prev = _imported.where((s) => s.id == id).firstOrNull;
  if (prev?.repo != null && prev?.repoDir != null) await excludeRepoScript(prev!.repo!, 'theme/${prev.repoDir}');
  await _dropThemes({id});
}

/// 删除主题记录、文件、选项与持久化渲染（不记入仓库排除）。
Future<void> _dropThemes(Set<String> ids) async {
  if (ids.isEmpty) return;
  final files = [for (final s in _imported) if (ids.contains(s.id)) s.file];
  _imported = [
    for (final s in _imported)
      if (!ids.contains(s.id)) s,
  ];
  _options.removeWhere((k, _) => ids.contains(k));
  _persistedRenders.removeWhere((_, v) => v is Map && ids.contains(v['id']));
  await _saveImported();
  for (final f in files) {
    await deletePluginFile(f);
  }
  await data.saveAppearanceOptions(_options);
  await _saveCache();
  _bump();
}

// ------------------------------------------------------------------ music repo

/// 让音乐仓库 [repoId] 的 `theme/` 主题与 [sources]（目录名 → 脚本）一致：校验并新增、原地更新、
/// 移除上游已删除的目录。主题 id 仍是 ext_ 加 @id；同 id 的手动导入主题被仓库接管（选项保留）。
/// 校验不过的目录跳过，已有旧版本时保留旧版本。
Future<ThemeFileSync> syncThemeRepoScripts(String repoId, Map<String, String> sources, Set<String> excluded) async {
  final result = ThemeFileSync();
  await initThemeRegistry();
  if (!pluginFoldersReady) return result;
  final existing = {for (final s in _imported) if (s.repo == repoId && s.repoDir != null) s.repoDir!: s};
  final keep = <String>{};
  for (final MapEntry(key: dir, value: raw) in sources.entries) {
    if (excluded.contains(dir)) continue;
    final text = raw.replaceFirst('\uFEFF', '');
    final prev = existing[dir];
    if (prev != null && prev.script == text) {
      keep.add(prev.id);
      continue;
    }
    try {
      if (text.trim().isEmpty) throw ThemeException(i18n.t('theme_import_err_empty'));
      if (text.length > maxThemeScriptLength) throw ThemeException(i18n.t('theme_import_err_too_large'));
      final meta = parseThemeMeta(text);
      if (meta.names.isEmpty) throw ThemeException(i18n.t('theme_import_err_no_name'));
      final id = _importedId(meta, text);
      final owner = _imported.where((s) => s.id == id).firstOrNull;
      if (owner != null && owner.repo != null && owner.repo != repoId) throw ThemeException('duplicate theme id $id');
      if (owner == null && _imported.length >= maxImportedThemes) throw ThemeException('too many themes');
      _describeCache[sha1.convert(utf8.encode(text)).toString()] = await _validate(text);
      final base = owner ?? prev;
      final rel = base?.file ?? newPluginRel(PluginKind.theme, id, taken: {for (final s in _imported) ?s.file});
      await whilePluginWriting(rel, () async {
        await writePluginFile(rel, text);
        await _register(id, text, rel, prev: base, repo: repoId, repoDir: dir);
      });
      keep.add(id);
      (owner == null && prev == null ? result.added : result.changed).add(id);
    } catch (e) {
      logger.log.warn('theme repo: skip $dir: $e');
      if (prev != null) keep.add(prev.id);
    }
  }
  // 上游删掉的目录，以及新版本换了 @id 留下的旧主题。
  final stale = {for (final s in existing.values) if (!keep.contains(s.id)) s.id};
  result.removed.addAll(stale);
  await _dropThemes(stale);
  return result;
}

/// 删除音乐仓库导入的主题；返回被删的 id。
Future<List<String>> removeRepoThemeScripts(String repoId) async {
  await initThemeRegistry();
  final ids = [for (final s in _imported) if (s.repo == repoId) s.id];
  await _dropThemes(ids.toSet());
  return ids;
}

int repoThemeCount(String repoId) => _imported.where((s) => s.repo == repoId).length;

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
    if (!pluginFoldersReady) continue;
    final script = legacyThemeScript(t);
    final rel = newPluginRel(PluginKind.theme, id, taken: {for (final s in [..._imported, ...added]) ?s.file});
    await writePluginFile(rel, script);
    added.add(ThemeScript(
      id: id,
      builtin: false,
      script: script,
      addedAt: DateTime.now().millisecondsSinceEpoch,
      file: rel,
      stamp: await _stampOf(rel),
    ));
  }
  if (added.isNotEmpty) {
    _imported = [..._imported, ...added];
    await _saveImported();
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
