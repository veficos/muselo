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
import '../music_repo.dart'
    show parseRepoUrl, refOf, fetchRepoHead, fetchRepoScripts, excludeRepoScript, isOfficialMusicRepo, musicRepoList;
import '../theme_engine/engine.dart';
import '../theme_engine/registry.dart' show ThemeMeta, parseThemeMeta, localizedText;

/// 均衡器注册表：内置均衡器脚本（assets/equalizers）、订阅仓库与单独导入的脚本、各脚本的选项取值与缓存。
///
/// 均衡器脚本只描述「由选项算出哪些滤波器」（见 assets/script/equalizer-runtime.js）；本文件负责运行脚本、
/// 缓存 describe（按脚本哈希）与 render（按脚本与选项）结果。
/// 脚本仓库有两种来源：音乐仓库（分类布局的 `equalizer/<目录>/latest.js`，由 music_repo 同步，
/// 脚本的 repo 是音乐仓库 id），以及旧版单独订阅的均衡器仓库（[equalizerRepoList]，每个顶层目录一个 `latest.js`）。

const builtinEqualizerIndexAsset = 'assets/equalizers/index.json';
const defaultEqualizerId = 'graphic10';
const equalizerRuntimeAsset = 'assets/script/equalizer-runtime.js';
const equalizerHost = '__museloEqualizerHost';
const maxEqualizerScriptLength = 500000;
const maxImportedEqualizers = 100;

/// 旧版官方均衡器仓库：均衡器已并入 muselo-source 的 `equalizer/` 文件夹，订阅了 muselo-source 后自动迁走。
const legacyEqualizerRepoUrl = 'https://gitee.com/veficos/muselo-equalizer.git';

const _autoCheckInterval = Duration(hours: 12);

class EqualizerException implements Exception {
  final String message;
  const EqualizerException(this.message);
  @override
  String toString() => message;
}

// ------------------------------------------------------------------ models

class EqualizerScript {
  final String id;
  final bool builtin;
  final String script;
  final String hash;
  final ThemeMeta meta;

  /// 单独导入时的下载地址（可检查更新）。
  final String? sourceUrl;

  /// 来自订阅仓库时：仓库 id 与目录名。
  final String? repo;
  final String? repoDir;
  final int? addedAt;
  final int? updatedAt;

  /// 脚本文件（相对插件根目录，如 `equalizer-source/ext_foo.js`）；内置脚本为 null。
  final String? file;

  /// 文件里现有内容的哈希；与 [hash] 不同（或 [file] 为 null）时保存会重写文件。
  final String? fileHash;

  /// 文件大小与修改时间，扫描时据此判断文件是否被改过。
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

  String get name => meta.name.isEmpty ? (repoDir ?? id) : meta.name;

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

  /// 只存元数据；脚本正文在 [file] 里。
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

  /// 旧版记录把脚本存在 `script` 字段里；新版由 [file] 读出后经 [script] 传入。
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

/// describe 的结果：选项定义与预设。
class EqualizerDescriptor {
  final List<Map<String, dynamic>> options;

  /// [{name, values}]。
  final List<Map<String, dynamic>> presets;
  const EqualizerDescriptor(this.options, this.presets);

  factory EqualizerDescriptor.fromJson(Map<String, dynamic> json) => EqualizerDescriptor(
    [for (final o in (json['options'] as List? ?? const [])) (o as Map).cast<String, dynamic>()],
    [for (final p in (json['presets'] as List? ?? const [])) (p as Map).cast<String, dynamic>()],
  );

  Map<String, dynamic> get defaults => {for (final o in options) o['key'] as String: o['default']};

  /// 与 [values] 完全一致的预设名称（补上默认值后比较）；没有时为 null。
  String? presetNameOf(Map<String, dynamic> values) {
    final current = {...defaults, ...values};
    for (final p in presets) {
      final v = {...defaults, ...((p['values'] as Map?)?.cast<String, dynamic>() ?? const {})};
      if (v.entries.every((e) => current[e.key] == e.value)) return localizedText(p['name']);
    }
    return null;
  }
}

/// render 的结果：前级增益（dB）与滤波器链（见 equalizer-runtime.js 的 normalizeStage）。
class EqualizerChain {
  final double preamp;
  final List<Map<String, dynamic>> stages;
  const EqualizerChain(this.preamp, this.stages);

  static const flat = EqualizerChain(0, []);

  factory EqualizerChain.fromJson(Map<String, dynamic> json) => EqualizerChain(
    (json['preamp'] as num?)?.toDouble() ?? 0,
    [for (final s in (json['stages'] as List? ?? const [])) (s as Map).cast<String, dynamic>()],
  );

  Map<String, dynamic> toJson() => {'preamp': preamp, 'stages': stages};
}

// ------------------------------------------------------------------ state

/// 脚本、选项或仓库发生变化时递增，界面据此刷新。
final equalizerRegistryRevision = ValueNotifier<int>(0);

/// 订阅的均衡器仓库。
final equalizerRepoList = ValueNotifier<List<Map<String, dynamic>>>(const []);

/// 正在检查更新的仓库 id。
final equalizerRepoBusy = ValueNotifier<Set<String>>(const {});

List<EqualizerScript> _builtin = const [];
List<EqualizerScript> _imported = const [];
Map<String, Map<String, dynamic>> _options = {};

/// sha → describe 结果（持久化）。
final Map<String, Map<String, dynamic>> _describeCache = {};

/// sha → describe 失败原因（仅本次运行）。
final Map<String, String> _describeErrors = {};

/// render 结果：内存里按完整键缓存；当前生效的一份持久化以便冷启动直接套用。
final Map<String, EqualizerChain> _renderMemo = {};
Map<String, dynamic>? _persistedRender;

Future<void>? _initFuture;

void _bump() => equalizerRegistryRevision.value++;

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
      // 文件被删掉：脚本随之移除。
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
      // 旧版存在数据库里的脚本：保存时搬进文件夹。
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
  equalizerRepoList.value = await data.getEqualizerRepos();
  if (dirty) await _saveImported();
}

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

/// 上次保存时记录的脚本文件，用来删掉已移除脚本的文件。
Set<String> _savedFiles = {};

/// 把内容有变化的脚本写进 `Plugins/equalizer-source`，删掉已移除脚本的文件，再保存元数据。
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

/// 均衡器脚本文件夹同步的结果。
class EqualizerFileSync {
  final added = <String>[];
  final changed = <String>[];
  final removed = <String>[];
  bool get isEmpty => added.isEmpty && changed.isEmpty && removed.isEmpty;
}

/// 校验失败、已经记过日志的文件（路径+内容哈希），同一内容不再重试。
final _rejectedFiles = <String>{};

/// 让均衡器脚本与 `Plugins/equalizer-source` 文件夹一致：文件被删的脚本移除（仓库里的目录记为不再导入），
/// 被改过的重新载入，新放入的 .js 经 describe 与试渲染校验后加入（id 为 ext_ 加脚本 @id，重复时跳过）。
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
  for (final e in excluded.entries) {
    final repo = equalizerRepoList.value.where((r) => r['id'] == e.key).firstOrNull;
    if (repo == null) {
      // 来自音乐仓库（分类布局）的脚本：记到音乐仓库的 excluded 里。
      for (final dir in e.value) {
        await excludeRepoScript(e.key, 'equalizer/$dir');
      }
      continue;
    }
    await _replaceRepo({
      ...repo,
      'excluded': {...(repo['excluded'] as List? ?? const []).map((v) => v.toString()), ...e.value}.toList(),
    });
  }
  if (!result.isEmpty) _bump();
  return result;
}

List<EqualizerScript> get builtinEqualizerScripts => _builtin;
List<EqualizerScript> get importedEqualizerScripts => _imported;
List<EqualizerScript> get allEqualizerScripts => [..._builtin, ..._imported];

EqualizerScript? findEqualizerScript(String? id) {
  if (id == null || id.isEmpty) return null;
  for (final s in allEqualizerScripts) {
    if (s.id == id) return s;
  }
  return null;
}

// ------------------------------------------------------------------ run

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

Map<String, dynamic> _renderContext(Map<String, dynamic> options) => {'options': options, 'platform': _platform, 'locale': _localeKey};

Future<List<ThemeJobResult>> _run(List<ThemeJob> jobs) => runHostedScriptJobs(equalizerRuntimeAsset, equalizerHost, jobs);

// ------------------------------------------------------------------ describe

EqualizerDescriptor? cachedEqualizerDescriptor(EqualizerScript s) {
  final json = _describeCache[s.hash];
  return json == null ? null : EqualizerDescriptor.fromJson(json);
}

String? equalizerDescribeError(EqualizerScript s) => _describeErrors[s.hash];

/// 为尚未描述过的脚本批量执行 describe。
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

Future<EqualizerDescriptor?> describeEqualizer(EqualizerScript s) async {
  await describeEqualizers([s]);
  return cachedEqualizerDescriptor(s);
}

// ------------------------------------------------------------------ options

Map<String, dynamic> equalizerOptionValues(String id) => Map.of(_options[id] ?? const {});

Future<void> setEqualizerOptionValues(String id, Map<String, dynamic> values) async {
  if (values.isEmpty) {
    _options.remove(id);
  } else {
    _options[id] = Map.of(values);
  }
  await data.saveEqualizerOptions(_options);
  _bump();
}

// ------------------------------------------------------------------ render

/// 渲染规则（equalizer-runtime.js，如自动前级增益的算法）变了就加一，让冷启动缓存里的旧结果失效。
const _renderRevision = 2;

String _renderKey(EqualizerScript s, Map<String, dynamic> options) {
  final sorted = Map.fromEntries(options.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  return '$_renderRevision|${s.hash}|${jsonEncode(sorted)}|$_platform|$_localeKey';
}

/// 冷启动缓存里 [s] 在 [options] 下的结果（与上次生效的一致时），不用跑脚本。
EqualizerChain? persistedEqualizerChain(EqualizerScript s, Map<String, dynamic> options) {
  final p = _persistedRender;
  if (p == null || p['key'] != _renderKey(s, options) || p['chain'] is! Map) return null;
  return EqualizerChain.fromJson((p['chain'] as Map).cast<String, dynamic>());
}

/// 渲染均衡器；[options] 为空时用保存的选项。[persist] 为 true 时写入冷启动缓存。失败抛出 [EqualizerException]。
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

// ------------------------------------------------------------------ import

String _cleanId(String raw) => raw.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');

/// 校验脚本：有 @name、能 describe、默认选项下能 render。返回 describe 结果。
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

/// 单独导入或放进文件夹的脚本 id：ext_ 加脚本 @id（没有 @id 时取名称与作者的哈希）。
String _importedId(ThemeMeta meta) {
  final raw = (meta.id ?? '').trim();
  return 'ext_${raw.isNotEmpty ? _cleanId(raw) : sha1.convert(utf8.encode('${meta.names['']}|${meta.author}')).toString().substring(0, 12)}';
}

/// 校验并导入单个均衡器脚本；同 id 的已导入脚本会被原地更新（保留选项）。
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

Future<String> _download(String url) async {
  final resp = await httpFetch(url, RequestOptions(timeout: 30000)).promise;
  if (!resp.ok) throw EqualizerException('HTTP ${resp.statusCode}');
  final body = resp.body;
  return (body is String ? body : resp.rawBody).replaceFirst('﻿', '');
}

/// 下载并导入单个均衡器脚本。
Future<EqualizerScript> importEqualizerFromUrl(String url) async {
  final u = url.trim();
  if (!RegExp(r'^https?://\S+$').hasMatch(u)) throw EqualizerException(i18n.t('equalizer_import_err_url'));
  return importEqualizerScript(await _download(u), sourceUrl: u);
}

/// 单独导入的脚本从来源重新下载；没变时返回 null。
Future<EqualizerScript?> updateEqualizerFromSource(String id) async {
  final s = _imported.where((t) => t.id == id).firstOrNull;
  final url = s?.sourceUrl;
  if (s == null || url == null) return null;
  final text = await _download(url);
  if (sha1.convert(utf8.encode(text)).toString() == s.hash) return null;
  return importEqualizerScript(text, sourceUrl: url);
}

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

// ------------------------------------------------------------------ repos

class EqualizerRepoSyncResult {
  final List<String> added = [];
  final List<String> updated = [];
  final List<String> removed = [];
  final List<String> failed = [];
  bool get changed => added.isNotEmpty || updated.isNotEmpty || removed.isNotEmpty;
}

Future<void> _saveRepos(List<Map<String, dynamic>> list) async {
  equalizerRepoList.value = list;
  await data.saveEqualizerRepos(list);
  _bump();
}

void _setBusy(String id, bool busy) {
  final next = {...equalizerRepoBusy.value};
  busy ? next.add(id) : next.remove(id);
  equalizerRepoBusy.value = next;
}

/// 仓库导入的脚本 id：`<仓库 id>.<目录名>`，更新时不变，选中的均衡器与选项都保留。
String _repoScriptId(String repoId, String dir) => '$repoId.${_cleanId(dir)}';

/// 让仓库的脚本与 [sources] 一致：校验并新增、原地更新、移除上游已删除的目录。校验不过的目录跳过。
/// [excluded] 为空时取旧版均衡器仓库记录里的 excluded。
Future<EqualizerRepoSyncResult> _syncRepo(String repoId, Map<String, String> sources, {Set<String>? excluded}) async {
  final result = EqualizerRepoSyncResult();
  final existing = {for (final s in _imported) if (s.repo == repoId) s.repoDir!: s};
  final now = DateTime.now().millisecondsSinceEpoch;
  final next = <String, EqualizerScript>{};
  final repo = equalizerRepoList.value.where((r) => r['id'] == repoId).firstOrNull;
  // 用户删掉了文件夹里的仓库脚本：之后更新不再导入该目录。
  excluded ??= {...(repo?['excluded'] as List? ?? const []).map((e) => e.toString())};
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
      // 新版本校验不过时保留旧版本。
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

/// 音乐仓库（分类布局）的 `equalizer/` 脚本同步；[sources] 为目录名 → 脚本。
Future<EqualizerRepoSyncResult> syncEqualizerRepoScripts(String repoId, Map<String, String> sources, Set<String> excluded) async {
  await initEqualizerRegistry();
  if (sources.isEmpty && !_imported.any((s) => s.repo == repoId)) return EqualizerRepoSyncResult();
  return _syncRepo(repoId, sources, excluded: excluded);
}

/// 删除音乐仓库导入的均衡器脚本；返回被删的 id。
Future<List<String>> removeRepoEqualizerScripts(String repoId) async {
  await initEqualizerRegistry();
  final ids = [for (final s in _imported) if (s.repo == repoId) s.id];
  await removeEqualizerScripts(ids);
  return ids;
}

/// 订阅了带均衡器的音乐仓库 [newRepoId] 后，把旧版官方均衡器仓库（muselo-equalizer）迁过去：
/// 同目录的脚本沿用旧脚本的选项，然后取消旧仓库的订阅。返回 旧脚本 id → 新脚本 id。
Future<Map<String, String>> adoptLegacyEqualizerRepo(String newRepoId) async {
  await initEqualizerRegistry();
  final legacy = equalizerRepoList.value.where(_isLegacyOfficialRepo).firstOrNull;
  if (legacy == null || !_imported.any((s) => s.repo == newRepoId)) return const {};
  final oldId = legacy['id'] as String;
  final map = <String, String>{};
  for (final s in _imported) {
    if (s.repo != oldId || s.repoDir == null) continue;
    final target = _imported.where((t) => t.repo == newRepoId && t.repoDir == s.repoDir).firstOrNull;
    if (target == null) continue;
    map[s.id] = target.id;
    final opts = _options[s.id];
    if (opts != null && !_options.containsKey(target.id)) _options[target.id] = Map.of(opts);
  }
  await data.saveEqualizerOptions(_options);
  await removeEqualizerRepo(oldId);
  return map;
}

/// 订阅均衡器仓库：下载并导入其中的均衡器脚本（分类布局取 `equalizer/` 下的，平铺布局取全部 `<目录>/latest.js`）。
Future<EqualizerRepoSyncResult> addEqualizerRepo(String url) async {
  await initEqualizerRegistry();
  final ref = parseRepoUrl(url);
  if (ref == null) throw EqualizerException(i18n.t('equalizer_repo_err_url'));
  if (equalizerRepoList.value.any((r) => refOf(r).url.toLowerCase() == ref.url.toLowerCase())) {
    throw EqualizerException(i18n.t('equalizer_repo_err_exists'));
  }
  final head = await fetchRepoHead(ref);
  final sources = await fetchRepoScripts(ref, head.sha);
  if (sources.isEmpty) throw EqualizerException(i18n.t('equalizer_repo_err_empty'));
  final now = DateTime.now().millisecondsSinceEpoch;
  final repoId = 'eqrepo_$now';
  final sync = await _syncRepo(repoId, sources);
  if (sync.added.isEmpty) throw EqualizerException(i18n.t('equalizer_repo_err_empty'));
  await _saveRepos([
    ...equalizerRepoList.value,
    {
      'id': repoId,
      'url': ref.url,
      'host': ref.host,
      'owner': ref.owner,
      'name': ref.name,
      'branch': head.branch,
      'commit': head.sha,
      'addedAt': now,
      'updatedAt': now,
      'checkedAt': now,
    },
  ]);
  return sync;
}

/// 检查并应用仓库更新；已是最新返回 null。
Future<EqualizerRepoSyncResult?> updateEqualizerRepo(String repoId) async {
  await initEqualizerRegistry();
  final repo = equalizerRepoList.value.where((r) => r['id'] == repoId).firstOrNull;
  if (repo == null || equalizerRepoBusy.value.contains(repoId)) return null;
  _setBusy(repoId, true);
  try {
    final ref = refOf(repo);
    final head = await fetchRepoHead(ref);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (head.sha == repo['commit']) {
      await _replaceRepo({...repo, 'checkedAt': now});
      return null;
    }
    final sources = await fetchRepoScripts(ref, head.sha);
    if (sources.isEmpty) throw EqualizerException(i18n.t('equalizer_repo_err_empty'));
    final sync = await _syncRepo(repoId, sources);
    await _replaceRepo({...repo, 'commit': head.sha, 'branch': head.branch, 'updatedAt': now, 'checkedAt': now});
    return sync;
  } finally {
    _setBusy(repoId, false);
  }
}

Future<void> _replaceRepo(Map<String, dynamic> repo) =>
    _saveRepos([for (final r in equalizerRepoList.value) r['id'] == repo['id'] ? repo : r]);

/// 取消订阅仓库并删除它导入的全部脚本；返回被删除的脚本 id。
Future<List<String>> removeEqualizerRepo(String repoId) async {
  final ids = [for (final s in _imported) if (s.repo == repoId) s.id];
  await removeEqualizerScripts(ids);
  await _saveRepos([for (final r in equalizerRepoList.value) if (r['id'] != repoId) r]);
  return ids;
}

int equalizerRepoScriptCount(String repoId) => _imported.where((s) => s.repo == repoId).length;

bool _isLegacyOfficialRepo(Map<String, dynamic> repo) =>
    refOf(repo).url.toLowerCase() == parseRepoUrl(legacyEqualizerRepoUrl)!.url.toLowerCase();

/// 官方仓库：muselo-source，或旧版的 muselo-equalizer。
bool isOfficialEqualizerRepo(Map<String, dynamic> repo) => isOfficialMusicRepo(repo) || _isLegacyOfficialRepo(repo);

/// 脚本所属的仓库记录：音乐仓库或旧版均衡器仓库。
Map<String, dynamic>? equalizerRepoOf(String? repoId) => repoId == null
    ? null
    : musicRepoList.value.where((r) => r['id'] == repoId).firstOrNull ??
        equalizerRepoList.value.where((r) => r['id'] == repoId).firstOrNull;

/// 启动后在后台检查超过 12 小时未检查的均衡器仓库，有变化时静默更新；返回有变化的仓库的同步结果。
Future<List<EqualizerRepoSyncResult>> autoUpdateEqualizerRepos() async {
  await initEqualizerRegistry();
  final out = <EqualizerRepoSyncResult>[];
  final now = DateTime.now().millisecondsSinceEpoch;
  for (final repo in [...equalizerRepoList.value]) {
    final checked = (repo['checkedAt'] as num?)?.toInt() ?? 0;
    if (now - checked < _autoCheckInterval.inMilliseconds) continue;
    try {
      final sync = await updateEqualizerRepo(repo['id'] as String);
      if (sync != null && sync.changed) out.add(sync);
    } catch (e) {
      logger.log.warn('equalizer repo auto update failed: ${refOf(repo).fullName}: $e');
    }
  }
  return out;
}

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
  equalizerRepoList.value = const [];
}
