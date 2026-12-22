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
import '../music_repo.dart' show RepoRef, parseRepoUrl, refOf, fetchRepoHead, fetchRepoScripts;
import '../theme_engine/engine.dart';
import '../theme_engine/registry.dart' show ThemeMeta, parseThemeMeta, localizedText;

/// 均衡器注册表：内置均衡器脚本（assets/equalizers）、订阅仓库与单独导入的脚本、各脚本的选项取值与缓存。
///
/// 均衡器脚本只描述「由选项算出哪些滤波器」（见 assets/script/equalizer-runtime.js）；本文件负责运行脚本、
/// 缓存 describe（按脚本哈希）与 render（按脚本与选项）结果，并管理订阅的均衡器仓库。
/// 仓库格式与音乐仓库相同：每个顶层目录下一个 `latest.js`。

const builtinEqualizerIndexAsset = 'assets/equalizers/index.json';
const defaultEqualizerId = 'graphic10';
const equalizerRuntimeAsset = 'assets/script/equalizer-runtime.js';
const equalizerHost = '__museloEqualizerHost';
const maxEqualizerScriptLength = 500000;
const maxImportedEqualizers = 100;

/// 官方均衡器仓库：第一次打开均衡器页时自动订阅。
const officialEqualizerRepoUrl = 'https://gitee.com/veficos/muselo-equalizer.git';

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
  EqualizerScript({
    required this.id,
    required this.builtin,
    required this.script,
    this.sourceUrl,
    this.repo,
    this.repoDir,
    this.addedAt,
    this.updatedAt,
  }) : hash = sha1.convert(utf8.encode(script)).toString(),
       meta = parseThemeMeta(script);

  String get name => meta.name.isEmpty ? (repoDir ?? id) : meta.name;

  Map<String, dynamic> toJson() => {
    'id': id,
    'script': script,
    if (sourceUrl != null) 'sourceUrl': sourceUrl,
    if (repo != null) 'repo': repo,
    if (repoDir != null) 'repoDir': repoDir,
    if (addedAt != null) 'addedAt': addedAt,
    if (updatedAt != null) 'updatedAt': updatedAt,
  };

  static EqualizerScript? fromJson(Map<String, dynamic> j) {
    if (j['id'] is! String || j['script'] is! String) return null;
    return EqualizerScript(
      id: j['id'] as String,
      builtin: false,
      script: j['script'] as String,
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
  _imported = [for (final j in await data.getEqualizerScripts()) ?EqualizerScript.fromJson(j)];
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
}

Future<void> _saveCache() {
  final live = {for (final s in allEqualizerScripts) s.hash};
  _describeCache.removeWhere((k, _) => !live.contains(k));
  return data.saveEqualizerCache({'describe': _describeCache, if (_persistedRender != null) 'render': _persistedRender});
}

Future<void> _saveImported() => data.saveEqualizerScripts([for (final s in _imported) s.toJson()]);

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

/// 校验并导入单个均衡器脚本；同 id 的已导入脚本会被原地更新（保留选项）。
Future<EqualizerScript> importEqualizerScript(String script, {String? sourceUrl}) async {
  await initEqualizerRegistry();
  final text = script.replaceFirst('﻿', '');
  final described = await _validate(text);
  final meta = parseThemeMeta(text);
  final raw = (meta.id ?? '').trim();
  final id = 'ext_${raw.isNotEmpty ? _cleanId(raw) : sha1.convert(utf8.encode('${meta.names['']}|${meta.author}')).toString().substring(0, 12)}';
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
Future<EqualizerRepoSyncResult> _syncRepo(String repoId, Map<String, String> sources) async {
  final result = EqualizerRepoSyncResult();
  final existing = {for (final s in _imported) if (s.repo == repoId) s.repoDir!: s};
  final now = DateTime.now().millisecondsSinceEpoch;
  final next = <String, EqualizerScript>{};
  for (final MapEntry(key: dir, value: raw) in sources.entries) {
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
    if (!sources.containsKey(e.key)) result.removed.add(e.value.id);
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

/// 订阅均衡器仓库：下载并导入其中每个 `<目录>/latest.js`。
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

RepoRef? get officialEqualizerRepoRef => parseRepoUrl(officialEqualizerRepoUrl);

bool isOfficialEqualizerRepo(Map<String, dynamic> repo) =>
    refOf(repo).url.toLowerCase() == officialEqualizerRepoRef!.url.toLowerCase();

bool get officialEqualizerRepoSubscribed => equalizerRepoList.value.any(isOfficialEqualizerRepo);

/// 第一次打开均衡器时自动订阅官方仓库（成功一次后不再自动加，用户删掉后也不会加回来）。
Future<void> ensureOfficialEqualizerRepo() async {
  await initEqualizerRegistry();
  if (await data.getEqualizerDefaultRepoApplied() != null || officialEqualizerRepoSubscribed) return;
  try {
    await addEqualizerRepo(officialEqualizerRepoUrl);
    await data.saveEqualizerDefaultRepoApplied(officialEqualizerRepoRef!.url);
  } catch (e) {
    logger.log.warn('subscribe official equalizer repo failed: $e');
  }
}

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
  equalizerRepoList.value = const [];
}
