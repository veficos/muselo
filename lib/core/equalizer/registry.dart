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
import '../source_repo.dart'
    show excludeRepoScript;
import '../theme_engine/engine.dart';
import '../theme_engine/registry.dart' show ThemeMeta, parseThemeMeta, localizedText;

// 均衡器注册表：管理内置脚本（assets/equalizers）、源仓库脚本和单独导入的脚本，以及各脚本的选项取值与缓存。
//
// 均衡器脚本只描述「由选项算出哪些滤波器」（运行环境见 assets/script/equalizer-runtime.js）。本文件负责
// 运行脚本，并缓存 describe（按脚本哈希）和 render（按脚本 + 选项）的结果。
// 仓库里的均衡器来自源仓库分类布局下的 `equalizer/<目录>/latest.js`，由 source_repo 同步，脚本的 repo
// 字段即源仓库 id。

/// 内置均衡器 id 列表的资源路径。
const builtinEqualizerIndexAsset = 'assets/equalizers/index.json';
/// 默认（回退）均衡器：内置的 10 段图示均衡器。
const defaultEqualizerId = 'graphic10';
const equalizerRuntimeAsset = 'assets/script/equalizer-runtime.js';
/// 运行时脚本里宿主对象的全局名。
const equalizerHost = '__museloEqualizerHost';
/// 单个脚本最大字符数。
const maxEqualizerScriptLength = 500000;
/// 单独导入脚本的数量上限。
const maxImportedEqualizers = 100;

/// 均衡器脚本校验、导入或渲染失败；[message] 可直接展示给用户。
class EqualizerException implements Exception {
  final String message;
  const EqualizerException(this.message);
  @override
  String toString() => message;
}

// ---- 模型 ----

/// 一个均衡器脚本及其元数据。[hash] 是脚本正文的 SHA-1，用作 describe 缓存键。
class EqualizerScript {
  final String id;
  final bool builtin;
  final String script;
  final String hash;
  final ThemeMeta meta;

  /// 从网址单独导入时的来源地址，用于检查更新。
  final String? sourceUrl;

  /// 来自源仓库时的仓库 id 与目录名。
  final String? repo;
  final String? repoDir;
  final int? addedAt;
  final int? updatedAt;

  /// 脚本文件路径（相对插件根目录，如 `equalizer-source/ext_foo.js`）；内置脚本为 null。
  final String? file;

  /// 文件中现有内容的哈希；与 [hash] 不同或 [file] 为 null 时，保存会重写文件。
  final String? fileHash;

  /// `大小:修改时间` 戳，扫描文件夹时据此判断文件是否被外部改过。
  final String? stamp;
  EqualizerScript({
    required this.id,
    required this.builtin,
    required this.script,
    this.sourceUrl,
    this.repo,
    this.repoDir,
    this.addedAt,
    this.updatedAt,
    this.file,
    this.fileHash,
    this.stamp,
  }) : hash = sha1.convert(utf8.encode(script)).toString(),
       meta = parseThemeMeta(script);

  /// 显示名：脚本 @name，缺失时用仓库目录名或 id。
  String get name => meta.name.isEmpty ? (repoDir ?? id) : meta.name;

  /// 返回绑定到文件 [file] 的副本；可同时替换正文和更新时间，[fileHash] 按新正文重算。
  EqualizerScript withFile(String file, String? stamp, {String? script, int? updatedAt}) => EqualizerScript(
    id: id,
    builtin: builtin,
    script: script ?? this.script,
    sourceUrl: sourceUrl,
    repo: repo,
    repoDir: repoDir,
    addedAt: addedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    file: file,
    fileHash: sha1.convert(utf8.encode(script ?? this.script)).toString(),
    stamp: stamp,
  );

  /// 序列化元数据；脚本正文保存在 [file] 里，不进 JSON。
  Map<String, dynamic> toJson() => {
    'id': id,
    if (file != null) 'file': file,
    if (fileHash != null) 'fileHash': fileHash,
    if (stamp != null) 'fileStamp': stamp,
    if (sourceUrl != null) 'sourceUrl': sourceUrl,
    if (repo != null) 'repo': repo,
    if (repoDir != null) 'repoDir': repoDir,
    if (addedAt != null) 'addedAt': addedAt,
    if (updatedAt != null) 'updatedAt': updatedAt,
  };

  /// 从元数据还原。新版记录的正文由调用方从 [file] 读出后经 [script] 传入；旧版记录正文在 `script` 字段里，
  /// 此时不绑定文件。缺少 id 或正文时返回 null。
  static EqualizerScript? fromJson(Map<String, dynamic> j, {String? script, String? stamp}) {
    final text = script ?? j['script'];
    if (j['id'] is! String || text is! String) return null;
    return EqualizerScript(
      id: j['id'] as String,
      builtin: false,
      script: text,
      file: script != null ? j['file'] as String? : null,
      fileHash: script != null ? sha1.convert(utf8.encode(script)).toString() : null,
      stamp: stamp,
      sourceUrl: j['sourceUrl'] as String?,
      repo: j['repo'] as String?,
      repoDir: j['repoDir'] as String?,
      addedAt: (j['addedAt'] as num?)?.toInt(),
      updatedAt: (j['updatedAt'] as num?)?.toInt(),
    );
  }
}

/// 脚本 describe 的结果：选项定义与预设。
class EqualizerDescriptor {
  final List<Map<String, dynamic>> options;

  /// 预设列表，每项为 `{name, values}`。
  final List<Map<String, dynamic>> presets;
  const EqualizerDescriptor(this.options, this.presets);

  factory EqualizerDescriptor.fromJson(Map<String, dynamic> json) => EqualizerDescriptor(
    [for (final o in (json['options'] as List? ?? const [])) (o as Map).cast<String, dynamic>()],
    [for (final p in (json['presets'] as List? ?? const [])) (p as Map).cast<String, dynamic>()],
  );

  /// 各选项的默认值。
  Map<String, dynamic> get defaults => {for (final o in options) o['key'] as String: o['default']};

  /// 与 [values] 完全一致的预设的本地化名称（两边都先补上默认值再比较）；没有匹配时为 null。
  String? presetNameOf(Map<String, dynamic> values) {
    final current = {...defaults, ...values};
    for (final p in presets) {
      final v = {...defaults, ...((p['values'] as Map?)?.cast<String, dynamic>() ?? const {})};
      if (v.entries.every((e) => current[e.key] == e.value)) return localizedText(p['name']);
    }
    return null;
  }
}

/// 脚本 render 的结果：前级增益（dB）与滤波器级列表（每级格式见 equalizer-runtime.js 的 normalizeStage）。
class EqualizerChain {
  final double preamp;
  final List<Map<String, dynamic>> stages;
  const EqualizerChain(this.preamp, this.stages);

  /// 无任何处理的直通链。
  static const flat = EqualizerChain(0, []);

  factory EqualizerChain.fromJson(Map<String, dynamic> json) => EqualizerChain(
    (json['preamp'] as num?)?.toDouble() ?? 0,
    [for (final s in (json['stages'] as List? ?? const [])) (s as Map).cast<String, dynamic>()],
  );

  Map<String, dynamic> toJson() => {'preamp': preamp, 'stages': stages};
}

// ---- 状态 ----

/// 脚本、选项或仓库变化时递增，界面监听它刷新。
final equalizerRegistryRevision = ValueNotifier<int>(0);

List<EqualizerScript> _builtin = const [];
List<EqualizerScript> _imported = const [];
/// 脚本 id → 已保存的选项取值。
Map<String, Map<String, dynamic>> _options = {};

/// 脚本哈希 → describe 结果，持久化保存。
final Map<String, Map<String, dynamic>> _describeCache = {};

/// 脚本哈希 → describe 失败原因，只在本次运行内有效。
final Map<String, String> _describeErrors = {};

/// render 结果按完整键缓存在内存里；当前生效的那一份另外持久化，冷启动时不用跑脚本即可套用。
final Map<String, EqualizerChain> _renderMemo = {};
Map<String, dynamic>? _persistedRender;

Future<void>? _initFuture;

void _bump() => equalizerRegistryRevision.value++;

/// 加载注册表（内置脚本、已导入脚本、选项与缓存），只执行一次，可重复调用。
Future<void> initEqualizerRegistry() => _initFuture ??= _init();

Future<void> _init() async {
  final ids = (jsonDecode(await rootBundle.loadString(builtinEqualizerIndexAsset)) as List).cast<String>();
  _builtin = [
    for (final id in ids) EqualizerScript(id: id, builtin: true, script: await rootBundle.loadString('assets/equalizers/$id.js')),
  ];
  final imported = <EqualizerScript>[];
  var dirty = false;
  for (final j in await data.getEqualizerScripts()) {
    final rel = j['file'];
    if (rel is String && pluginFoldersReady) {
      final text = await readPluginFile(rel);
      // 脚本文件已被删除，记录也随之移除
      if (text == null) {
        dirty = true;
        continue;
      }
      final s = EqualizerScript.fromJson(j, script: text, stamp: await _stampOf(rel));
      if (s != null) imported.add(s);
    } else {
      final s = EqualizerScript.fromJson(j);
      if (s == null) continue;
      imported.add(s);
      // 旧版把脚本存在数据库里，标记脏以便保存时搬进插件文件夹
      if (pluginFoldersReady) dirty = true;
    }
  }
  _imported = imported;
  _savedFiles = {for (final s in imported) ?s.file};
  _options = {
    for (final e in (await data.getEqualizerOptions()).entries)
      if (e.value is Map) e.key: (e.value as Map).cast<String, dynamic>(),
  };
  final cache = await data.getEqualizerCache();
  final describe = cache['describe'];
  if (describe is Map) {
    for (final e in describe.entries) {
      if (e.value is Map) _describeCache[e.key.toString()] = (e.value as Map).cast<String, dynamic>();
    }
  }
  if (cache['render'] is Map) _persistedRender = (cache['render'] as Map).cast<String, dynamic>();
  if (dirty) await _saveImported();
}

/// 保存缓存，顺带剔除已不存在的脚本的 describe 结果。
Future<void> _saveCache() {
  final live = {for (final s in allEqualizerScripts) s.hash};
  _describeCache.removeWhere((k, _) => !live.contains(k));
  return data.saveEqualizerCache({'describe': _describeCache, if (_persistedRender != null) 'render': _persistedRender});
}

Future<String?> _stampOf(String rel) async {
  try {
    final st = await pluginFileOf(rel).stat();
    return '${st.size}:${st.modified.millisecondsSinceEpoch}';
  } catch (_) {
    return null;
  }
}

/// 上次保存时的脚本文件集合，用来找出并删除已移除脚本的文件。
Set<String> _savedFiles = {};

/// 把内容有变化的脚本写进 `Plugins/equalizer-source`，删除已移除脚本的文件，再保存元数据。
///
/// 写入期间把文件登记到 `pendingPluginWrites`，防止文件夹同步把正在写的文件当成外部新增。
/// 插件文件夹不可用时只保存元数据。
Future<void> _saveImported() async {
  if (pluginFoldersReady) {
    final taken = {for (final s in _imported) ?s.file};
    final writing = <String>[];
    try {
      final next = <EqualizerScript>[];
      for (final s in _imported) {
        if (s.file != null && s.fileHash == s.hash) {
          next.add(s);
          continue;
        }
        final rel = s.file ?? newPluginRel(PluginKind.equalizer, s.id, taken: taken);
        taken.add(rel);
        pendingPluginWrites.add(rel);
        writing.add(rel);
        await writePluginFile(rel, s.script);
        next.add(s.withFile(rel, await _stampOf(rel)));
      }
      _imported = next;
      final live = {for (final s in next) ?s.file};
      for (final rel in _savedFiles.difference(live)) {
        await deletePluginFile(rel);
      }
      _savedFiles = live;
      await data.saveEqualizerScripts([for (final s in _imported) s.toJson()]);
    } finally {
      pendingPluginWrites.removeAll(writing);
    }
    return;
  }
  await data.saveEqualizerScripts([for (final s in _imported) s.toJson()]);
}

/// [syncEqualizerFiles] 的结果：新增、内容变化、移除的脚本 id。
class EqualizerFileSync {
  final added = <String>[];
  final changed = <String>[];
  final removed = <String>[];
  bool get isEmpty => added.isEmpty && changed.isEmpty && removed.isEmpty;
}

/// 已校验失败并记过日志的文件（`路径#内容哈希`），内容不变就不再重试。
final _rejectedFiles = <String>{};

/// 让均衡器脚本与 `Plugins/equalizer-source` 文件夹保持一致：
/// - 文件被删的脚本移除；来自源仓库的还会把目录记入仓库的 excluded，之后同步不再导入；
/// - 被外部改过的文件重新载入；
/// - 新放入的 .js 经 describe 与试渲染校验后加入，id 为 `ext_` 加脚本 @id，重复或超出上限时跳过。
Future<EqualizerFileSync> syncEqualizerFiles() async {
  final result = EqualizerFileSync();
  if (!pluginFoldersReady) return result;
  await initEqualizerRegistry();
  final files = {for (final f in await listPluginFiles(PluginKind.equalizer)) f.rel: f};
  var dirty = false;
  final kept = <EqualizerScript>[];
  final excluded = <String, Set<String>>{};
  for (final s in _imported) {
    final rel = s.file;
    if (rel == null || pendingPluginWrites.contains(rel)) {
      kept.add(s);
      continue;
    }
    if (!files.containsKey(rel)) {
      result.removed.add(s.id);
      if (s.repo != null && s.repoDir != null) (excluded[s.repo!] ??= {}).add(s.repoDir!);
      dirty = true;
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
    final next = s.withFile(rel, stamp, script: text, updatedAt: DateTime.now().millisecondsSinceEpoch);
    kept.add(next);
    dirty = true;
    if (next.hash != s.hash) result.changed.add(s.id);
  }
  _imported = kept;
  _savedFiles.removeWhere((rel) => !files.containsKey(rel));
  _options.removeWhere((k, _) => result.removed.contains(k));
  final known = {for (final s in _imported) ?s.file};
  for (final f in files.values) {
    if (known.contains(f.rel) || pendingPluginWrites.contains(f.rel)) continue;
    final text = await readPluginFile(f.rel);
    if (text == null || text.trim().isEmpty) continue;
    final key = '${f.rel}#${sha1.convert(utf8.encode(text))}';
    if (_rejectedFiles.contains(key)) continue;
    try {
      final described = await _validate(text);
      final id = _importedId(parseThemeMeta(text));
      if (_imported.any((s) => s.id == id)) throw EqualizerException('duplicate equalizer id $id');
      if (_imported.length >= maxImportedEqualizers) throw EqualizerException('too many equalizers');
      final now = DateTime.now().millisecondsSinceEpoch;
      final s = EqualizerScript(id: id, builtin: false, script: text, addedAt: now, updatedAt: now)
          .withFile(f.rel, await _stampOf(f.rel));
      _describeCache[s.hash] = described;
      _imported = [..._imported, s];
      _savedFiles.add(f.rel);
      result.added.add(id);
      dirty = true;
    } catch (e) {
      _rejectedFiles.add(key);
      logger.log.warn('equalizer plugin ${f.rel} skipped: $e');
    }
  }
  if (dirty) {
    await _saveImported();
    await data.saveEqualizerOptions(_options);
    await _saveCache();
  }
  // 用户删掉了来自源仓库的均衡器文件：记入该仓库的 excluded，之后同步不再导入
  for (final e in excluded.entries) {
    for (final dir in e.value) {
      await excludeRepoScript(e.key, 'equalizer/$dir');
    }
  }
  if (!result.isEmpty) _bump();
  return result;
}

/// 内置脚本。
List<EqualizerScript> get builtinEqualizerScripts => _builtin;
/// 单独导入与源仓库导入的脚本。
List<EqualizerScript> get importedEqualizerScripts => _imported;
List<EqualizerScript> get allEqualizerScripts => [..._builtin, ..._imported];

/// 按 id 查找脚本，空 id 或找不到时返回 null。
EqualizerScript? findEqualizerScript(String? id) {
  if (id == null || id.isEmpty) return null;
  for (final s in allEqualizerScripts) {
    if (s.id == id) return s;
  }
  return null;
}

// ---- 运行脚本 ----

String get _platform => Platform.isIOS
    ? 'ios'
    : Platform.isWindows
        ? 'windows'
        : Platform.isLinux
            ? 'linux'
            : Platform.isMacOS
                ? 'macos'
                : 'android';

String get _localeKey => i18n.locale.replaceAll('_', '-');

/// render 时传给脚本的上下文：选项、平台与界面语言。
Map<String, dynamic> _renderContext(Map<String, dynamic> options) => {'options': options, 'platform': _platform, 'locale': _localeKey};

Future<List<ThemeJobResult>> _run(List<ThemeJob> jobs) => runHostedScriptJobs(equalizerRuntimeAsset, equalizerHost, jobs);

// ---- describe ----

/// 已缓存的 describe 结果，未描述过时返回 null。
EqualizerDescriptor? cachedEqualizerDescriptor(EqualizerScript s) {
  final json = _describeCache[s.hash];
  return json == null ? null : EqualizerDescriptor.fromJson(json);
}

/// 本次运行中该脚本 describe 失败的原因。
String? equalizerDescribeError(EqualizerScript s) => _describeErrors[s.hash];

/// 为尚未描述过（也未失败过）的脚本批量执行 describe，结果写入缓存。
Future<void> describeEqualizers(Iterable<EqualizerScript> scripts) async {
  final pending = [
    for (final s in scripts)
      if (!_describeCache.containsKey(s.hash) && !_describeErrors.containsKey(s.hash)) s,
  ];
  if (pending.isEmpty) return;
  final results = await _run([for (final s in pending) ThemeJob.describe(s.script)]);
  for (var i = 0; i < pending.length; i++) {
    final r = results[i];
    if (r.ok) {
      _describeCache[pending[i].hash] = r.data!;
    } else {
      _describeErrors[pending[i].hash] = r.error!;
      logger.log.warn('equalizer describe failed: ${pending[i].id}: ${r.error}');
    }
  }
  await _saveCache();
  _bump();
}

/// describe 单个脚本并返回结果，失败时返回 null。
Future<EqualizerDescriptor?> describeEqualizer(EqualizerScript s) async {
  await describeEqualizers([s]);
  return cachedEqualizerDescriptor(s);
}

// ---- 选项 ----

/// 脚本 [id] 已保存的选项取值（副本），未设置过时为空。
Map<String, dynamic> equalizerOptionValues(String id) => Map.of(_options[id] ?? const {});

/// 保存脚本 [id] 的选项取值；传空 Map 表示恢复默认。
Future<void> setEqualizerOptionValues(String id, Map<String, dynamic> values) async {
  if (values.isEmpty) {
    _options.remove(id);
  } else {
    _options[id] = Map.of(values);
  }
  await data.saveEqualizerOptions(_options);
  _bump();
}

// ---- render ----

/// 渲染规则版本。equalizer-runtime.js 的渲染规则（如自动前级增益算法）变化时加一，使冷启动缓存的旧结果失效。
const _renderRevision = 2;

/// render 缓存键：规则版本、脚本哈希、按键排序后的选项、平台、语言。
String _renderKey(EqualizerScript s, Map<String, dynamic> options) {
  final sorted = Map.fromEntries(options.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  return '$_renderRevision|${s.hash}|${jsonEncode(sorted)}|$_platform|$_localeKey';
}

/// 若 [s] 在 [options] 下正好是上次生效的组合，直接返回持久化的结果，无需跑脚本；否则返回 null。
EqualizerChain? persistedEqualizerChain(EqualizerScript s, Map<String, dynamic> options) {
  final p = _persistedRender;
  if (p == null || p['key'] != _renderKey(s, options) || p['chain'] is! Map) return null;
  return EqualizerChain.fromJson((p['chain'] as Map).cast<String, dynamic>());
}

/// 渲染均衡器得到滤波器链；[options] 为 null 时用已保存的选项。
///
/// 优先命中内存缓存（最多约 120 条）或冷启动缓存。[persist] 为 true 时把结果写入冷启动缓存。
/// 脚本出错时抛 [EqualizerException]。
Future<EqualizerChain> renderEqualizer(EqualizerScript s, {Map<String, dynamic>? options, bool persist = false}) async {
  final values = options ?? equalizerOptionValues(s.id);
  final key = _renderKey(s, values);
  var chain = _renderMemo[key] ?? persistedEqualizerChain(s, values);
  if (chain == null) {
    final r = (await _run([ThemeJob.render(s.script, _renderContext(values))])).single;
    if (!r.ok) throw EqualizerException(r.error!);
    chain = EqualizerChain.fromJson(r.data!);
  }
  if (_renderMemo.length > 120) _renderMemo.remove(_renderMemo.keys.first);
  _renderMemo[key] = chain;
  if (persist && _persistedRender?['key'] != key) {
    _persistedRender = {'key': key, 'chain': chain.toJson()};
    unawaited(_saveCache());
  }
  return chain;
}

// ---- 导入 ----

/// 把任意字符串变成可用作 id 的形式（非 `[A-Za-z0-9_.-]` 字符替换为 `_`）。
String _cleanId(String raw) => raw.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');

/// 校验脚本：非空、不超长、有 @name、能 describe、默认选项下能 render。返回 describe 结果。
Future<Map<String, dynamic>> _validate(String text) async {
  if (text.trim().isEmpty) throw EqualizerException(i18n.t('equalizer_import_err_empty'));
  if (text.length > maxEqualizerScriptLength) throw EqualizerException(i18n.t('equalizer_import_err_too_large'));
  if (parseThemeMeta(text).names.isEmpty) throw EqualizerException(i18n.t('equalizer_import_err_no_name'));
  final results = await _run([ThemeJob.describe(text), ThemeJob.render(text, _renderContext(const {}))]);
  for (final r in results) {
    if (!r.ok) throw EqualizerException(r.error!);
  }
  return results.first.data!;
}

/// 单独导入或放进文件夹的脚本 id：`ext_` 加脚本 @id；没有 @id 时取名称与作者哈希的前 12 位。
String _importedId(ThemeMeta meta) {
  final raw = (meta.id ?? '').trim();
  return 'ext_${raw.isNotEmpty ? _cleanId(raw) : sha1.convert(utf8.encode('${meta.names['']}|${meta.author}')).toString().substring(0, 12)}';
}

/// 校验并导入单个均衡器脚本（会去掉 BOM）。同 id 的已导入脚本原地更新，保留其选项与文件位置。
Future<EqualizerScript> importEqualizerScript(String script, {String? sourceUrl}) async {
  await initEqualizerRegistry();
  final text = script.replaceFirst('﻿', '');
  final described = await _validate(text);
  final id = _importedId(parseThemeMeta(text));
  final prev = _imported.where((s) => s.id == id).firstOrNull;
  if (prev == null && _imported.length >= maxImportedEqualizers) {
    throw EqualizerException(i18n.t('equalizer_import_err_too_many', {'max': maxImportedEqualizers}));
  }
  final now = DateTime.now().millisecondsSinceEpoch;
  final next = EqualizerScript(
    id: id,
    builtin: false,
    script: text,
    sourceUrl: sourceUrl ?? prev?.sourceUrl,
    addedAt: prev?.addedAt ?? now,
    updatedAt: now,
    file: prev?.file,
  );
  _describeCache[next.hash] = described;
  _imported = [for (final s in _imported) if (s.id != id) s, next];
  await _saveImported();
  await _saveCache();
  _bump();
  return next;
}

/// 下载脚本文本（30 秒超时），去掉 BOM。
Future<String> _download(String url) async {
  final resp = await httpFetch(url, RequestOptions(timeout: 30000)).promise;
  if (!resp.ok) throw EqualizerException('HTTP ${resp.statusCode}');
  final body = resp.body;
  return (body is String ? body : resp.rawBody).replaceFirst('﻿', '');
}

/// 从 http(s) 地址下载并导入单个均衡器脚本，记录来源以便日后更新。
Future<EqualizerScript> importEqualizerFromUrl(String url) async {
  final u = url.trim();
  if (!RegExp(r'^https?://\S+$').hasMatch(u)) throw EqualizerException(i18n.t('equalizer_import_err_url'));
  return importEqualizerScript(await _download(u), sourceUrl: u);
}

/// 从来源地址重新下载单独导入的脚本；内容没变或没有来源时返回 null。
Future<EqualizerScript?> updateEqualizerFromSource(String id) async {
  final s = _imported.where((t) => t.id == id).firstOrNull;
  final url = s?.sourceUrl;
  if (s == null || url == null) return null;
  final text = await _download(url);
  if (sha1.convert(utf8.encode(text)).toString() == s.hash) return null;
  return importEqualizerScript(text, sourceUrl: url);
}

/// 删除导入的脚本及其选项（内置脚本不受影响）。
Future<void> removeEqualizerScripts(Iterable<String> ids) async {
  final set = ids.toSet();
  if (set.isEmpty) return;
  _imported = [for (final s in _imported) if (!set.contains(s.id)) s];
  _options.removeWhere((k, _) => set.contains(k));
  await _saveImported();
  await data.saveEqualizerOptions(_options);
  await _saveCache();
  _bump();
}

// ---- 源仓库 ----

/// 一次源仓库同步的结果：新增、更新、移除的脚本 id，以及校验失败的目录名。
class EqualizerRepoSyncResult {
  final List<String> added = [];
  final List<String> updated = [];
  final List<String> removed = [];
  final List<String> failed = [];
  bool get changed => added.isNotEmpty || updated.isNotEmpty || removed.isNotEmpty;
}

/// 仓库脚本的 id：`<仓库 id>.<目录名>`。更新时 id 不变，所以选中状态与选项都能保留。
String _repoScriptId(String repoId, String dir) => '$repoId.${_cleanId(dir)}';

/// 让该仓库的脚本与 [sources] 一致：校验后新增或原地更新，移除上游已删除的目录；[excluded] 中的目录不导入。
/// 校验失败的目录记入 failed 并保留旧版本（如有）。
Future<EqualizerRepoSyncResult> _syncRepo(String repoId, Map<String, String> sources, {Set<String> excluded = const {}}) async {
  final result = EqualizerRepoSyncResult();
  final existing = {for (final s in _imported) if (s.repo == repoId) s.repoDir!: s};
  final now = DateTime.now().millisecondsSinceEpoch;
  final next = <String, EqualizerScript>{};
  for (final MapEntry(key: dir, value: raw) in sources.entries) {
    if (excluded.contains(dir)) continue;
    final text = raw.replaceFirst('﻿', '');
    final prev = existing[dir];
    if (prev != null && prev.script == text) {
      next[dir] = prev;
      continue;
    }
    try {
      final described = await _validate(text);
      final s = EqualizerScript(
        id: _repoScriptId(repoId, dir),
        builtin: false,
        script: text,
        repo: repoId,
        repoDir: dir,
        addedAt: prev?.addedAt ?? now,
        updatedAt: now,
        file: prev?.file,
      );
      _describeCache[s.hash] = described;
      next[dir] = s;
      (prev == null ? result.added : result.updated).add(s.id);
    } catch (e) {
      logger.log.warn('equalizer repo: skip $dir: $e');
      result.failed.add(dir);
      // 新版本校验不过时继续使用旧版本
      if (prev != null) next[dir] = prev;
    }
  }
  for (final e in existing.entries) {
    if (!next.containsKey(e.key)) result.removed.add(e.value.id);
  }
  _imported = [
    for (final s in _imported) if (s.repo != repoId) s,
    ...next.values,
  ];
  _options.removeWhere((k, _) => result.removed.contains(k));
  await _saveImported();
  await data.saveEqualizerOptions(_options);
  await _saveCache();
  _bump();
  return result;
}

/// 同步源仓库（分类布局）的 `equalizer/` 脚本；[sources] 为 目录名 → 脚本正文。
Future<EqualizerRepoSyncResult> syncEqualizerRepoScripts(String repoId, Map<String, String> sources, Set<String> excluded) async {
  await initEqualizerRegistry();
  if (sources.isEmpty && !_imported.any((s) => s.repo == repoId)) return EqualizerRepoSyncResult();
  return _syncRepo(repoId, sources, excluded: excluded);
}

/// 删除某个源仓库导入的全部均衡器脚本，返回被删除的 id。
Future<List<String>> removeRepoEqualizerScripts(String repoId) async {
  await initEqualizerRegistry();
  final ids = [for (final s in _imported) if (s.repo == repoId) s.id];
  await removeEqualizerScripts(ids);
  return ids;
}

/// 某个源仓库导入的均衡器数量。
int equalizerRepoScriptCount(String repoId) => _imported.where((s) => s.repo == repoId).length;

@visibleForTesting
Future<EqualizerRepoSyncResult> syncEqualizerRepoForTest(String repoId, Map<String, String> sources) => _syncRepo(repoId, sources);

@visibleForTesting
void resetEqualizerRegistryForTest() {
  _initFuture = null;
  _builtin = const [];
  _imported = const [];
  _options = {};
  _describeCache.clear();
  _describeErrors.clear();
  _renderMemo.clear();
  _persistedRender = null;
  _savedFiles = {};
  _rejectedFiles.clear();
}
