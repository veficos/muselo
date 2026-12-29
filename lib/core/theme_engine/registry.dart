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
import '../source_repo.dart' show excludeRepoScript;
import 'engine.dart';

// 外观主题注册表：管理内置主题脚本（assets/themes）、导入的主题脚本、各主题的选项取值以及运行结果缓存。
//
// 主题脚本只负责「由选项算出主题数据」；本文件把脚本、用户选项和运行环境交给 [runThemeJobs]，
// 并缓存 describe 结果（按脚本哈希，持久化）与 render 结果（按脚本、选项、深浅色、平台和语言）。

const builtinThemeIndexAsset = 'assets/themes/index.json';
const defaultLightThemeId = 'muselo_white';
const defaultDarkThemeId = 'muselo_dark';
/// 单个主题脚本的字符数上限。
const maxThemeScriptLength = 1000000;
/// 最多可导入的主题数。
const maxImportedThemes = 50;

/// 导入主题的 id 前缀，避免与内置主题重名。
const importedThemeIdPrefix = 'ext_';

/// 主题导入、校验或渲染失败；[message] 可直接展示给用户。
class ThemeException implements Exception {
  final String message;
  const ThemeException(this.message);
  @override
  String toString() => message;
}

// ------------------------------------------------------------------ 元数据

/// 脚本头部块注释中的元数据：@name、@name:zh-tw 等本地化名称、@id、@version、@author、@description。
/// 其他标签（如 @homepage）不读取；名称、描述等字段会截断到固定长度。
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

/// 解析脚本开头 `/** ... */` 中的 `@tag[:locale] value` 行；没有头部注释时返回空元数据。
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

/// 取多语言文本，优先级：当前语言 → 无语言标记 → 简体中文 → 英文 → 任意非空值。[value] 也可以是普通字符串。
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

// ------------------------------------------------------------------ 模型

/// 一个主题脚本（内置或导入），构造时计算内容 sha1 并解析元数据。
class ThemeScript {
  final String id;
  final bool builtin;
  final String script;
  final String hash;
  final ThemeMeta meta;
  final String? sourceUrl;
  final int? addedAt;
  final int? updatedAt;

  /// 导入主题的脚本文件，相对插件根目录（如 `theme-source/ext_foo.js`）；内置主题为 null。
  final String? file;

  /// 文件大小与修改时间的组合，扫描时据此判断文件是否被外部改过。
  final String? stamp;

  /// 来自源仓库 `theme/<目录>` 时的仓库 id 与目录名；手动导入时为 null。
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

  /// 持久化用的记录，只含元数据；脚本正文保存在 [file] 中。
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

/// describe 的结果：主题适用的外观与选项定义。
class ThemeDescriptor {
  /// `light` / `dark` / `both`。
  final String appearance;
  final List<Map<String, dynamic>> options;
  const ThemeDescriptor(this.appearance, this.options);

  factory ThemeDescriptor.fromJson(Map<String, dynamic> json) => ThemeDescriptor(
    json['appearance']?.toString() ?? 'light',
    [for (final o in (json['options'] as List? ?? const [])) (o as Map).cast<String, dynamic>()],
  );

  bool supports(bool dark) => appearance == 'both' || (appearance == 'dark') == dark;

  /// 各选项的默认值。
  Map<String, dynamic> get defaults => {for (final o in options) o['key'] as String: o['default']};
}

/// 主题列表中的一项：脚本、描述、按请求的深浅色渲染出的预览，以及失败原因。
class ThemeEntry {
  final ThemeScript script;
  final ThemeDescriptor? descriptor;
  final Map<String, dynamic>? preview;
  final String? error;
  const ThemeEntry(this.script, this.descriptor, this.preview, this.error);
}

// ------------------------------------------------------------------ 状态

/// 主题脚本、选项或缓存变化时递增，界面监听它刷新。
final themeRegistryRevision = ValueNotifier<int>(0);

List<ThemeScript> _builtin = const [];
List<ThemeScript> _imported = const [];
Map<String, Map<String, dynamic>> _options = {};

/// 脚本 sha1 → describe 结果（持久化）。
final Map<String, Map<String, dynamic>> _describeCache = {};

/// 脚本 sha1 → describe 失败原因（只在本次运行内记忆，下次启动会重试）。
final Map<String, String> _describeErrors = {};

/// render 结果：内存中按完整键缓存（有上限）；另外把每侧当前主题的结果持久化，供冷启动直接使用。
final Map<String, Map<String, dynamic>> _renderMemo = {};
Map<String, dynamic> _persistedRenders = {};

Future<void>? _initFuture;

void _bump() => themeRegistryRevision.value++;

/// 加载内置主题、导入主题、选项与缓存；只执行一次，可重复 await。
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
      // 旧版把脚本存在数据库里，这里搬到主题脚本文件夹。
      if (!pluginFoldersReady) continue;
      text = t['script'] as String;
      rel = newPluginRel(PluginKind.theme, id, taken: {for (final s in imported) ?s.file});
      await writePluginFile(rel, text);
      migrated = true;
    } else if (rel != null && pluginFoldersReady) {
      text = await readPluginFile(rel);
      // 文件已被删除，主题随之移除。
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
}

/// 文件的 `大小:修改时间` 戳；文件不存在时返回 null。
Future<String?> _stampOf(String rel) async {
  try {
    final st = await pluginFileOf(rel).stat();
    return '${st.size}:${st.modified.millisecondsSinceEpoch}';
  } catch (_) {
    return null;
  }
}

Future<void> _saveImported() => data.saveAppearanceThemes([for (final s in _imported) s.toJson()]);

/// 保存缓存前先清掉已不存在脚本的 describe 结果。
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

/// 对尚未 describe 过（且本次运行未失败过）的脚本批量执行 describe，并持久化缓存。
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

// ------------------------------------------------------------------ 选项

/// 主题 [id] 保存的选项值副本；未设置过时为空。
Map<String, dynamic> themeOptionValues(String id) => Map.of(_options[id] ?? const {});

/// 保存主题 [id] 的选项值；传空 map 表示恢复默认。
Future<void> setThemeOptionValues(String id, Map<String, dynamic> values) async {
  if (values.isEmpty) {
    _options.remove(id);
  } else {
    _options[id] = Map.of(values);
  }
  await data.saveAppearanceOptions(_options);
  _bump();
}

// ------------------------------------------------------------------ 渲染

/// 传给主题脚本的 `ctx.platform`：android、ios、windows、linux、macos。
/// 只识别 android / ios 的旧脚本会走自己的默认分支，照常能渲染。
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

/// render 缓存键：选项按 key 排序后序列化，保证同一组选项得到同一个键。
String _renderKey(ThemeScript s, bool dark, Map<String, dynamic> options) {
  final sorted = Map.fromEntries(options.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  return '${s.hash}|${dark ? 'd' : 'l'}|${jsonEncode(sorted)}|$_platform|$_localeKey';
}

/// 写入内存缓存，超过 80 项时淘汰最早插入的一项。
void _memo(String key, Map<String, dynamic> value) {
  if (_renderMemo.length > 80) _renderMemo.remove(_renderMemo.keys.first);
  _renderMemo[key] = value;
}

/// 渲染主题；[options] 为 null 时使用已保存的选项。
/// 指定 [persistAs]（`light` / `dark`）时优先读冷启动缓存，并把结果写回该槽位。失败抛 [ThemeException]。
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

/// 列出适用于 [dark] 一侧的全部主题，并用各自保存的选项批量渲染预览。
/// describe 失败的主题也会列出（带错误），以便用户看到并删除。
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

// ------------------------------------------------------------------ 导入

/// 导入主题的 id：[importedThemeIdPrefix] 加脚本 @id（非法字符替换为 `_`）；没有 @id 时用名称与作者的哈希。
String _importedId(ThemeMeta meta, String script) {
  final raw = (meta.id ?? '').trim();
  final base = raw.isNotEmpty
      ? raw.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')
      : sha1.convert(utf8.encode('${meta.names['']}|${meta.author}')).toString().substring(0, 12);
  return '$importedThemeIdPrefix$base';
}

/// 校验并导入主题脚本，返回导入后的脚本。同 id 的已导入主题被原地更新（保留选项）。
/// 脚本为空、过大、缺少 @name、无法渲染或导入数量超限时抛 [ThemeException]。
Future<ThemeScript> importThemeScript(String script, {String? sourceUrl}) async {
  await initThemeRegistry();
  final text = script.replaceFirst('﻿', '');
  if (text.trim().isEmpty) throw ThemeException(i18n.t('theme_import_err_empty'));
  if (text.length > maxThemeScriptLength) throw ThemeException(i18n.t('theme_import_err_too_large'));
  final meta = parseThemeMeta(text);
  if (meta.names.isEmpty) throw ThemeException(i18n.t('theme_import_err_no_name'));
  // 先 describe 再用默认选项试渲染一次，确认脚本确实能产出主题。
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

/// 把已写好的脚本文件 [rel] 登记为主题 [id]，替换同 id 的旧记录，并保存、通知刷新。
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

/// 校验脚本：能 describe，且能用默认选项渲染出主题。返回 describe 结果；失败抛 [ThemeException]。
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

/// 主题脚本同步的结果（新增、修改、删除的主题 id）。
class ThemeFileSync {
  final added = <String>[];
  final changed = <String>[];
  final removed = <String>[];
  bool get isEmpty => added.isEmpty && changed.isEmpty && removed.isEmpty;
}

/// 校验失败且已记日志的文件（`路径#内容哈希`），内容不变就不再重试，避免每次扫描刷日志。
final _rejectedThemeFiles = <String>{};

/// 让导入主题与 `Plugins/theme-source` 文件夹保持一致：文件被删的主题移除，被改过的重新载入，
/// 新放入的 .js 经 describe 与试渲染校验后加为主题（id 为 ext_ 加 @id，与已有主题重复则跳过）。
/// 正在由应用自己写入的文件（[pendingPluginWrites]）不参与比较。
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
      // 用户删掉了仓库主题的文件：之后同步不再导入该目录。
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

/// 从网址下载并导入主题脚本。
Future<ThemeScript> importThemeFromUrl(String url) async {
  final u = url.trim();
  if (!RegExp(r'^https?://\S+$').hasMatch(u)) throw ThemeException(i18n.t('theme_import_err_url'));
  final resp = await httpFetch(u, RequestOptions(timeout: 30000)).promise;
  if (!resp.ok) throw ThemeException('HTTP ${resp.statusCode}');
  final body = resp.body;
  final text = body is String ? body : (resp.rawBody.isNotEmpty ? resp.rawBody : '');
  return importThemeScript(text, sourceUrl: u);
}

/// 从导入来源重新下载；脚本内容没变时返回 null。
Future<ThemeScript?> updateThemeFromSource(String id) async {
  final s = _imported.where((t) => t.id == id).firstOrNull;
  final url = s?.sourceUrl;
  if (s == null || url == null) return null;
  final resp = await httpFetch(url, RequestOptions(timeout: 30000)).promise;
  if (!resp.ok) throw ThemeException('HTTP ${resp.statusCode}');
  final body = resp.body;
  final text = (body is String ? body : resp.rawBody).replaceFirst('﻿', '');
  if (sha1.convert(utf8.encode(text)).toString() == s.hash) return null;
  // 新版本若声明了不同的 @id，会作为另一个主题导入；旧主题保留，正在用的主题不会突然消失。
  return importThemeScript(text, sourceUrl: url);
}

/// 用户删除主题；来自源仓库的主题同时记入该仓库的排除列表，之后同步不再导入。
Future<void> removeThemeScript(String id) async {
  final prev = _imported.where((s) => s.id == id).firstOrNull;
  if (prev?.repo != null && prev?.repoDir != null) await excludeRepoScript(prev!.repo!, 'theme/${prev.repoDir}');
  await _dropThemes({id});
}

/// 删除主题记录、脚本文件、选项与持久化的渲染结果（不写仓库排除列表）。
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

// ------------------------------------------------------------------ 源仓库

/// 让源仓库 [repoId] 的 `theme/` 主题与 [sources]（目录名 → 脚本）一致：校验后新增、原地更新，并移除上游已删除的目录。
/// 主题 id 规则同手动导入（ext_ 加 @id）；同 id 的手动导入主题会被仓库接管（选项保留），属于其他仓库则跳过。
/// 校验失败的目录跳过，已有旧版本时保留旧版本。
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
  // 上游已删除的目录，以及新版本换了 @id 后留下的旧主题。
  final stale = {for (final s in existing.values) if (!keep.contains(s.id)) s.id};
  result.removed.addAll(stale);
  await _dropThemes(stale);
  return result;
}

/// 删除源仓库导入的全部主题，返回被删除的 id。
Future<List<String>> removeRepoThemeScripts(String repoId) async {
  await initThemeRegistry();
  final ids = [for (final s in _imported) if (s.repo == repoId) s.id];
  await _dropThemes(ids.toSet());
  return ids;
}

/// 源仓库导入的主题数。
int repoThemeCount(String repoId) => _imported.where((s) => s.repo == repoId).length;
