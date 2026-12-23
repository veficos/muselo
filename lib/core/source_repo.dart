import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show md5;
import 'package:flutter/foundation.dart';

import '../config/legacy_values.dart' show legacyTruthy;
import '../lang/i18n.dart';
import '../store/setting/state.dart';
import '../store/user_api/index.dart' as user_api;
import '../utils/data.dart' as data;
import '../utils/log.dart' as logger;
import '../config/global_data.dart' show muselo;
import '../utils/music_sdk/api_source.dart' show userApiKindOf;
import '../utils/request.dart';
import '../utils/tools.dart' show toast;
import 'api_source.dart';
import 'equalizer/index.dart' show removeRepoEqualizers, syncRepoEqualizers, repoEqualizerCount;
import 'theme.dart' show removeRepoThemes, syncRepoThemes;
import 'theme_engine/registry.dart' show repoThemeCount;
import 'user_api.dart' show removeUserApi, scriptGroups, setUserApiList;

/// 源仓库：订阅一个公开 Git 仓库，导入其中的 `latest.js` 脚本。五类源（平台源、音乐源、音频源、主题、均衡器）
/// 的仓库都走这里，「源管理」各分类与首次启动引导共用同一份仓库列表。
///
/// 两种布局：
/// - 分类布局：`<种类>/<目录>/latest.js`，种类为 [repoScriptKinds]，一个仓库就能提供五类脚本（官方 muselo-source 即此布局）；
/// - 平铺布局：`<目录>/latest.js`，全部当作自定义源（种类看脚本头 @type），常见于只收录音乐源的第三方仓库。
/// 仓库里只要有一个分类目录，就按分类布局处理，顶层的平铺目录忽略。
///
/// 仓库记录（存储键 `@music_repo`）：
/// `{id, url, host, owner, name, branch, commit, addedAt, updatedAt, checkedAt, excluded: [dir]}`。
/// `excluded` 里自定义源记目录名，主题与均衡器记 `theme/<目录>`、`equalizer/<目录>`。
/// 从仓库导入的源在源信息里带 `repo`（仓库 id）、`repoDir`（目录名）与 `repoHash`（脚本 md5），
/// 更新时据此原地替换脚本，源 id 不变，当前选中的源不受影响。

const _maxScriptLength = 9000000;
const _maxSources = 200;

/// 分类布局的种类文件夹。
const repoScriptKinds = {'music', 'audio', 'platform', 'theme', 'equalizer'};

/// 自定义源（user_api）的三类。
const _userApiKinds = {'music', 'audio', 'platform'};
const _autoCheckInterval = Duration(hours: 12);
const _initTimeout = Duration(seconds: 20);

/// 官方源仓库：首次启动引导里下载并导入，「源管理」里没订阅时提供一键订阅。
const officialSourceRepoUrl = 'https://gitee.com/veficos/muselo-source.git';

class SourceRepoException implements Exception {
  final String message;
  const SourceRepoException(this.message);
  @override
  String toString() => message;
}

class RepoRef {
  final String host;
  final String owner;
  final String name;
  const RepoRef(this.host, this.owner, this.name);
  String get url => 'https://$host/$owner/$name';
  String get fullName => '$owner/$name';
}

/// 解析仓库地址。接受 `https://host/owner/repo(.git)` 及其网页地址
/// （如 `.../tree/main`、`.../-/tree/main`、`.../src/branch/main`）。
RepoRef? parseRepoUrl(String input) {
  final text = input.trim();
  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(text)) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  final segs = <String>[];
  for (final s in uri.pathSegments) {
    if (s.isEmpty) continue;
    if (const {'-', 'tree', 'blob', 'src', 'raw', 'commits', 'releases'}.contains(s)) break;
    segs.add(s);
  }
  if (segs.length < 2) return null;
  var name = segs.last;
  if (name.toLowerCase().endsWith('.git')) name = name.substring(0, name.length - 4);
  if (name.isEmpty) return null;
  final owner = segs.sublist(0, segs.length - 1).join('/');
  return RepoRef(uri.host.toLowerCase(), owner, name);
}

/// 看起来是代码仓库地址（不是单个脚本链接）：常见托管平台的 `owner/repo` 地址或以 `.git` 结尾。
/// 导入链接、粘贴剪贴板时据此转为添加源仓库；其他自建平台的仓库可以在「添加源仓库」里直接填写。
bool looksLikeRepoUrl(String input) {
  final text = input.trim();
  final uri = Uri.tryParse(text);
  if (uri == null || parseRepoUrl(text) == null) return false;
  final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.any((s) => s == 'raw' || s == 'blob')) return false;
  if (segs.last.toLowerCase().endsWith('.git')) return true;
  final host = uri.host.toLowerCase();
  const hosts = {'github.com', 'gitee.com', 'gitlab.com', 'codeberg.org', 'bitbucket.org'};
  if (!hosts.contains(host) && !host.startsWith('gitlab.')) return false;
  final repoPart = segs.takeWhile((s) => !const {'-', 'tree', 'src', 'commits', 'releases'}.contains(s)).toList();
  if (repoPart.length < 2) return false;
  // 带 /tree/main 等网页路径的仓库页面
  if (repoPart.length < segs.length) return true;
  // 文件链接（…/latest.js、…/x.json）不是仓库。
  return !repoPart.last.contains('.');
}

RepoRef refOf(Map<String, dynamic> repo) =>
    RepoRef(repo['host'].toString(), repo['owner'].toString(), repo['name'].toString());

/// 已订阅的仓库。
final sourceRepoList = ValueNotifier<List<Map<String, dynamic>>>(const []);

/// 正在检查更新的仓库 id。
final sourceRepoBusy = ValueNotifier<Set<String>>(const {});

bool _loaded = false;

Future<void> initSourceRepos() async {
  if (_loaded) return;
  _loaded = true;
  sourceRepoList.value = await data.getSourceRepoList();
}

Future<void> _saveRepos(List<Map<String, dynamic>> list) async {
  sourceRepoList.value = list;
  await data.saveSourceRepoList(list);
}

void _setBusy(String id, bool busy) {
  final next = {...sourceRepoBusy.value};
  busy ? next.add(id) : next.remove(id);
  sourceRepoBusy.value = next;
}

/// smart HTTP 端点按 Git 客户端身份访问：部分托管平台（如 Gitee）会拦截浏览器 UA 访问 info/refs。
const _gitHeaders = {'Accept': '*/*', 'User-Agent': 'git/2.47.0', 'Git-Protocol': 'version=1'};

/// 取默认分支与最新提交。先走 Git smart HTTP 的 info/refs（各大托管平台都可匿名访问）；
/// Gitee 的 info/refs 被拒（401/403/404，或返回的不是 refs 列表）时改用开放 API 查默认分支。
Future<({String sha, String branch})> _fetchHead(RepoRef ref) async {
  int? status;
  try {
    final resp = await httpFetch(
      '${ref.url}.git/info/refs?service=git-upload-pack',
      RequestOptions(binary: true, timeout: 30000, headers: _gitHeaders, cache: null),
    ).promise;
    status = resp.statusCode;
    if (resp.ok) {
      final body = resp.body;
      final text = latin1.decode(body is Uint8List ? body : const <int>[]);
      final head = RegExp(r'([0-9a-f]{40}) HEAD\x00([^\n]*)').firstMatch(text);
      if (head != null) {
        final branch = RegExp(r'symref=HEAD:refs/heads/(\S+)').firstMatch(head.group(2)!)?.group(1) ?? '';
        return (sha: head.group(1)!, branch: branch);
      }
    }
    logger.log.warn('source repo info/refs failed: ${ref.fullName}: HTTP ${resp.statusCode}');
  } catch (e) {
    if (ref.host != 'gitee.com') rethrow;
    logger.log.warn('source repo info/refs failed: ${ref.fullName}: $e');
  }
  if (ref.host == 'gitee.com') return _fetchGiteeHead(ref);
  if (status == 401 || status == 403 || status == 404 || status == 200) {
    throw SourceRepoException('${i18n.t('source_repo_err_not_found')} (HTTP $status)');
  }
  throw SourceRepoException('HTTP $status');
}

/// Gitee 开放 API：仓库信息里的默认分支 → 该分支的最新提交。
Future<({String sha, String branch})> _fetchGiteeHead(RepoRef ref) async {
  final api = 'https://gitee.com/api/v5/repos/${ref.owner}/${ref.name}';
  final info = await httpFetch(api, RequestOptions(timeout: 30000)).promise;
  final repo = info.body;
  if (!info.ok || repo is! Map) {
    throw SourceRepoException('${i18n.t('source_repo_err_not_found')} (HTTP ${info.statusCode})');
  }
  final branch = repo['default_branch']?.toString() ?? 'master';
  final b = await httpFetch('$api/branches/${Uri.encodeComponent(branch)}', RequestOptions(timeout: 30000)).promise;
  final sha = b.body is Map ? (b.body['commit'] is Map ? b.body['commit']['sha']?.toString() : null) : null;
  if (!b.ok || sha == null || !RegExp(r'^[0-9a-f]{40}$').hasMatch(sha)) {
    throw SourceRepoException('${i18n.t('source_repo_err_not_found')} (HTTP ${b.statusCode})');
  }
  return (sha: sha, branch: branch);
}

/// 仓库是分类布局（键形如 `<种类>/<目录>`）。
bool isKindLayout(Map<String, String> all) => all.keys.any((k) => k.contains('/'));

/// 从 [_fetchSources] 的结果里挑出 [kinds] 类脚本，键为目录名。平铺布局的仓库只在 [flat] 时整体返回。
Map<String, String> repoScriptsOfKinds(Map<String, String> all, Set<String> kinds, {bool flat = false}) {
  if (!isKindLayout(all)) return flat ? Map.of(all) : <String, String>{};
  return {
    for (final e in all.entries)
      if (e.key.contains('/') && kinds.contains(e.key.substring(0, e.key.indexOf('/'))))
        e.key.substring(e.key.indexOf('/') + 1): e.value,
  };
}

/// 有分类目录时丢掉顶层平铺目录。
List<String> _layoutKeys(Iterable<String> keys) {
  final list = keys.toList();
  return list.any((k) => k.contains('/')) ? [for (final k in list) if (k.contains('/')) k] : list;
}

/// `latest.js` 的路径（压缩包内去掉第一层之后，或 Gitee 目录树里）→ 脚本键：`<目录>` 或 `<种类>/<目录>`。
String? _scriptKeyOf(List<String> parts) {
  if (parts.isEmpty || parts.last != 'latest.js') return null;
  if (parts.length == 2) {
    final dir = parts[0];
    return dir.isEmpty || dir.startsWith('.') ? null : dir;
  }
  if (parts.length == 3 && repoScriptKinds.contains(parts[0])) {
    final dir = parts[1];
    return dir.isEmpty || dir.startsWith('.') ? null : '${parts[0]}/$dir';
  }
  return null;
}

List<String> _archiveUrls(RepoRef ref, String sha) {
  final o = ref.owner, n = ref.name;
  switch (ref.host) {
    case 'github.com':
      return ['https://codeload.github.com/$o/$n/zip/$sha'];
  }
  if (ref.host.contains('gitlab')) return ['${ref.url}/-/archive/$sha/$n-$sha.zip'];
  // Gitea / Forgejo / Codeberg，其次按 GitLab 自建实例的格式尝试。
  return ['${ref.url}/archive/$sha.zip', '${ref.url}/-/archive/$sha/$n-$sha.zip'];
}

Future<Uint8List> _download(RepoRef ref, String sha) async {
  Object? lastError;
  for (final url in _archiveUrls(ref, sha)) {
    try {
      final resp = await httpFetch(url, RequestOptions(binary: true, timeout: 120000)).promise;
      final body = resp.body;
      if (resp.ok && body is Uint8List && body.length > 4 && body[0] == 0x50 && body[1] == 0x4b) return body;
      lastError = 'HTTP ${resp.statusCode}';
    } catch (e) {
      lastError = e;
    }
  }
  throw SourceRepoException('${i18n.t('source_repo_err_download')} ($lastError)');
}

/// 解压并挑出 `<目录>/latest.js` 与 `<种类>/<目录>/latest.js`（隐藏目录除外），按键排序。
Map<String, String> _extractSources(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final found = <String, ArchiveFile>{};
  for (final file in archive.files) {
    if (!file.isFile) continue;
    final parts = file.name.replaceAll('\\', '/').split('/');
    // 压缩包里第一层是 <仓库名>-<提交> 目录。
    if (parts.length < 3) continue;
    final key = _scriptKeyOf(parts.sublist(1));
    if (key != null) found[key] = file;
  }
  final out = <String, String>{};
  for (final key in _layoutKeys(found.keys)..sort()) {
    final content = found[key]!.readBytes();
    if (content == null || content.length > _maxScriptLength) continue;
    out[key] = utf8.decode(content, allowMalformed: true);
    if (out.length >= _maxSources) break;
  }
  return out;
}

/// 取仓库在 [sha] 时全部 `<目录>/latest.js`。
/// Gitee 的压缩包下载对非命令行客户端要求人机验证，所以改用开放 API 列目录树、再逐个取 raw 文件。
Future<Map<String, String>> _fetchSources(RepoRef ref, String sha) async {
  if (ref.host != 'gitee.com') {
    final bytes = await _download(ref, sha);
    return Isolate.run(() => _extractSources(bytes));
  }
  final tree = await httpFetch(
    'https://gitee.com/api/v5/repos/${ref.owner}/${ref.name}/git/trees/$sha?recursive=1',
    RequestOptions(timeout: 30000),
  ).promise;
  final body = tree.body;
  if (!tree.ok || body is! Map || body['tree'] is! List) {
    throw SourceRepoException('${i18n.t('source_repo_err_download')} (HTTP ${tree.statusCode})');
  }
  final blobs = <String, String>{};
  final dirs = _layoutKeys([
    for (final item in body['tree'] as List)
      if (item is Map && item['type'] == 'blob' && ((item['size'] as num?) ?? 0) <= _maxScriptLength)
        ?_scriptKeyOf((item['path']?.toString() ?? '').split('/')),
  ])..sort();
  for (final item in body['tree'] as List) {
    if (item is Map && item['sha'] != null) blobs[item['path']?.toString() ?? ''] = item['sha'].toString();
  }
  final picked = dirs.take(_maxSources).toList();
  final out = <String, String>{};
  // 小并发逐个下载，任何一个失败都中止，避免把半个仓库当成完整状态同步（会误删源）。
  for (var i = 0; i < picked.length; i += 4) {
    await Future.wait([
      for (final dir in picked.skip(i).take(4))
        () async {
          final resp = await httpFetch(
            'https://gitee.com/${ref.owner}/${ref.name}/raw/$sha/$dir/latest.js',
            RequestOptions(binary: true, timeout: 60000),
          ).promise;
          final bytes = resp.body;
          if (resp.ok && bytes is Uint8List) {
            out[dir] = utf8.decode(bytes, allowMalformed: true);
            return;
          }
          // raw 地址被拦（例如要求登录或人机验证）时，按目录树里的 blob sha 走开放 API 取内容。
          final blob = blobs['$dir/latest.js'];
          final api = blob == null
              ? null
              : await httpFetch('https://gitee.com/api/v5/repos/${ref.owner}/${ref.name}/git/blobs/$blob', RequestOptions(timeout: 60000)).promise;
          final data = api?.body;
          if (api == null || !api.ok || data is! Map || data['encoding'] != 'base64' || data['content'] is! String) {
            throw SourceRepoException('${i18n.t('source_repo_err_download')} ($dir: HTTP ${resp.statusCode}/${api?.statusCode})');
          }
          out[dir] = utf8.decode(base64.decode((data['content'] as String).replaceAll(RegExp(r'\s'), '')), allowMalformed: true);
        }(),
    ]);
  }
  return {for (final dir in picked) if (out[dir] != null) dir: out[dir]!};
}

String _hash(String script) => md5.convert(utf8.encode(script)).toString();

class RepoSyncResult {
  /// 自定义源（音乐源、音频源、平台源）的 id。
  final List<String> added = [];
  final List<String> updated = [];
  final List<String> removed = [];
  final List<String> failed = [];

  /// 同一仓库里的主题与均衡器脚本 id（分类布局）。
  final List<String> extraAdded = [];
  final List<String> extraUpdated = [];
  final List<String> extraRemoved = [];
  int get addedCount => added.length + extraAdded.length;
  int get updatedCount => updated.length + extraUpdated.length;
  int get removedCount => removed.length + extraRemoved.length;
  bool get changed => addedCount > 0 || updatedCount > 0 || removedCount > 0;
}

/// 让该仓库的脚本与 [all]（[_fetchSources] 的结果）一致：新增、原地更新、移除上游已删除的目录。
/// 分类布局时主题与均衡器也一并同步。
Future<RepoSyncResult> _sync(
  Map<String, dynamic> repo,
  Map<String, String> all, {
  void Function(int done, int total)? onProgress,
}) async {
  final result = RepoSyncResult();
  final repoId = repo['id'] as String;
  final excluded = {...(repo['excluded'] as List? ?? const []).map((e) => e.toString())};
  final sources = repoScriptsOfKinds(all, _userApiKinds, flat: true);
  final existing = {
    for (final api in data.currentUserApiList())
      if (api['repo'] == repoId) api['repoDir'].toString(): api,
  };
  final targets = sources.entries.where((e) => !excluded.contains(e.key)).toList();
  var done = 0;
  for (final MapEntry(key: dir, value: script) in targets) {
    onProgress?.call(done, targets.length);
    final hash = _hash(script);
    final extra = {'repo': repoId, 'repoDir': dir, 'repoHash': hash};
    try {
      final prev = existing[dir];
      if (prev == null) {
        // 仓库会自己推送更新，关闭脚本自带的更新提示。
        final info = await data.addUserApi(script, {...extra, 'allowShowUpdateAlert': false});
        result.added.add(info['id'] as String);
      } else if (prev['repoHash'] != hash) {
        await data.updateUserApiScript(prev['id'] as String, script, extra);
        result.updated.add(prev['id'] as String);
      }
    } catch (e) {
      logger.log.warn('source repo: skip $dir: $e');
      result.failed.add(dir);
    }
    done++;
  }
  onProgress?.call(done, targets.length);
  final stale = [
    for (final e in existing.entries)
      if (!sources.containsKey(e.key)) e.value['id'] as String,
  ];
  if (stale.isNotEmpty) {
    await removeUserApi([...stale]);
    result.removed.addAll(stale);
    reconcileApiSources();
  }
  setUserApiList(data.currentUserApiList());
  await _syncExtraKinds(repoId, all, excluded, result);
  return result;
}

Set<String> _excludedOfKind(Set<String> excluded, String kind) => {
      for (final e in excluded)
        if (e.startsWith('$kind/')) e.substring(kind.length + 1),
    };

/// 分类布局仓库里的主题与均衡器；平铺布局的仓库不含这两类，跳过（仓库从分类改回平铺时也清掉已导入的）。
Future<void> _syncExtraKinds(String repoId, Map<String, String> all, Set<String> excluded, RepoSyncResult result) async {
  final kinded = isKindLayout(all);
  try {
    final eq = await syncRepoEqualizers(
      repoId,
      kinded ? repoScriptsOfKinds(all, const {'equalizer'}) : const {},
      _excludedOfKind(excluded, 'equalizer'),
    );
    result.extraAdded.addAll(eq.added);
    result.extraUpdated.addAll(eq.updated);
    result.extraRemoved.addAll(eq.removed);
  } catch (e) {
    logger.log.warn('source repo: equalizer sync failed: $e');
  }
  try {
    final th = await syncRepoThemes(
      repoId,
      kinded ? repoScriptsOfKinds(all, const {'theme'}) : const {},
      _excludedOfKind(excluded, 'theme'),
    );
    result.extraAdded.addAll(th.added);
    result.extraUpdated.addAll(th.changed);
    result.extraRemoved.addAll(th.removed);
  } catch (e) {
    logger.log.warn('source repo: theme sync failed: $e');
  }
}

String _kindOfId(String id) => userApiKindOf(user_api.state.list.where((a) => a['id'] == id).firstOrNull);

/// 把音乐源切换到 [id] 并等待初始化结果；成功返回 true。
Future<bool> _tryActivate(String id) async {
  final completer = Completer<bool>();
  void onStatus(user_api.UserApiStatus status, [String? _]) {
    if (completer.isCompleted) return;
    if (legacyTruthy(status.status)) {
      completer.complete(true);
    } else if (status.message != 'initing') {
      completer.complete(false);
    }
  }

  user_api.event.on('status_changed', onStatus);
  try {
    setApiSource(id);
    return await completer.future.timeout(_initTimeout, onTimeout: () => false);
  } finally {
    user_api.event.off('status_changed', onStatus);
  }
}

/// 当前选中的音乐源存在且初始化成功。
bool activeUserApiWorks() {
  final active = settingState.setting['common.apiSource'];
  return user_api.state.list.any((a) => a['id'] == active && userApiKindOf(a) == 'music') && legacyTruthy(user_api.state.status.status);
}

/// 只保留 [kind] 类的源 id。
List<String> userApiIdsOfKind(Iterable<String> ids, String kind) => [for (final id in ids) if (_kindOfId(id) == kind) id];

enum SourceRepoStage { connect, download, import, init }

class SourceRepoProgress {
  final SourceRepoStage stage;
  final int done;
  final int total;
  final String name;
  const SourceRepoProgress(this.stage, {this.done = 0, this.total = 0, this.name = ''});
}

class SourceRepoAddResult {
  final String repoId;
  final RepoSyncResult sync;
  final String? activeName;
  final bool hadWorkingSource;

  /// 仓库里初始化成功的音频源、平台源名称（以、连接；没有时为 null）。
  final String? audioActiveName;
  final String? platformActiveName;
  const SourceRepoAddResult(this.repoId, this.sync, this.activeName, this.hadWorkingSource, [this.audioActiveName, this.platformActiveName]);
}

/// 仓库导入的各类脚本数（[repoScriptKinds] 顺序，只含数量大于 0 的）。
Map<String, int> repoKindCounts(String repoId) {
  final counts = <String, int>{};
  for (final a in user_api.state.list) {
    if (a['repo'] == repoId) counts.update(userApiKindOf(a), (n) => n + 1, ifAbsent: () => 1);
  }
  final themes = repoThemeCount(repoId);
  final eqs = repoEqualizerCount(repoId);
  return {
    for (final k in repoScriptKinds)
      if ((k == 'theme' ? themes : k == 'equalizer' ? eqs : counts[k] ?? 0) > 0) k: k == 'theme' ? themes : k == 'equalizer' ? eqs : counts[k]!,
  };
}

/// 「平台源 3 · 音乐源 5 · 主题 2」式的摘要。
String repoKindSummary(String repoId) => [
      for (final e in repoKindCounts(repoId).entries) '${i18n.t('source_name_${e.key}')} ${e.value}',
    ].join(' · ');

String? _nameOf(String? id) =>
    id == null ? null : user_api.state.list.where((a) => a['id'] == id).firstOrNull?['name']?.toString();

/// [ids] 里有 [kind]（`audio` 或 `platform`）类脚本时重新加载这一类全部脚本并等它们初始化完；
/// 返回 [ids] 中初始化成功的脚本名称。
Future<String?> autoActivateScriptSources(Iterable<String> ids, String kind) async {
  final scripts = userApiIdsOfKind(ids, kind);
  if (scripts.isEmpty) return null;
  await scriptGroups[kind]!.reload();
  await muselo.apiInitFuture(kind).timeout(_initTimeout, onTimeout: () => false);
  final names = [
    for (final id in scripts)
      if (legacyTruthy(user_api.state.statusOf(kind, id).status)) ?_nameOf(id),
  ];
  return names.isEmpty ? null : names.join('、');
}

/// 添加仓库：下载、导入全部 latest.js，按脚本种类分到音乐源、音频源与平台源；
/// 音频源与平台源全部启动，音乐源自动挑出一个可用的。
/// [autoActivate] 为 false 时不挑音乐源，由调用方（首次启动引导）让用户自己挑选。
Future<SourceRepoAddResult> addSourceRepo(
  String url, {
  void Function(SourceRepoProgress p)? onProgress,
  bool autoActivate = true,
}) async {
  await initSourceRepos();
  final ref = parseRepoUrl(url);
  if (ref == null) throw SourceRepoException(i18n.t('source_repo_err_url'));
  if (sourceRepoList.value.any((r) => refOf(r).url.toLowerCase() == ref.url.toLowerCase())) {
    throw SourceRepoException(i18n.t('source_repo_err_exists'));
  }
  onProgress?.call(const SourceRepoProgress(SourceRepoStage.connect));
  final head = await _fetchHead(ref);
  onProgress?.call(const SourceRepoProgress(SourceRepoStage.download));
  final sources = await _fetchSources(ref, head.sha);
  if (sources.isEmpty) throw SourceRepoException(i18n.t('source_repo_err_empty'));

  final now = DateTime.now().millisecondsSinceEpoch;
  final repo = <String, dynamic>{
    'id': 'repo_$now',
    'url': ref.url,
    'host': ref.host,
    'owner': ref.owner,
    'name': ref.name,
    'branch': head.branch,
    'commit': head.sha,
    'addedAt': now,
    'updatedAt': now,
    'checkedAt': now,
    'excluded': <String>[],
  };
  final sync = await _sync(
    repo,
    sources,
    onProgress: (done, total) => onProgress?.call(SourceRepoProgress(SourceRepoStage.import, done: done, total: total)),
  );
  if (sync.added.isEmpty && sync.extraAdded.isEmpty) throw SourceRepoException(i18n.t('source_repo_err_empty'));
  await _saveRepos([...sourceRepoList.value, repo]);

  final repoId = repo['id'] as String;
  final hadWorking = activeUserApiWorks();
  final audio = autoActivateScriptSources(sync.added, 'audio');
  final platform = autoActivateScriptSources(sync.added, 'platform');
  final music = userApiIdsOfKind(sync.added, 'music');
  if (!autoActivate || hadWorking || music.isEmpty) {
    return SourceRepoAddResult(repoId, sync, null, hadWorking, await audio, await platform);
  }
  // 音乐源同时只运行一个脚本，逐个尝试；全部失败则停在第一个上，便于用户看到失败状态。
  final activeId = await autoActivateUserApi(
    music,
    onTry: (id) => onProgress?.call(SourceRepoProgress(SourceRepoStage.init, name: _nameOf(id) ?? '')),
  );
  if (activeId == null && settingState.setting['common.apiSource'] != music.first) setApiSource(music.first);
  return SourceRepoAddResult(repoId, sync, _nameOf(activeId), hadWorking, await audio, await platform);
}

/// 检查并应用仓库更新；已是最新返回 null。当前使用的源脚本被更新时会重新初始化。
Future<RepoSyncResult?> updateSourceRepo(String repoId) async {
  await initSourceRepos();
  final repo = sourceRepoList.value.where((r) => r['id'] == repoId).firstOrNull;
  if (repo == null || sourceRepoBusy.value.contains(repoId)) return null;
  _setBusy(repoId, true);
  try {
    final ref = refOf(repo);
    final head = await _fetchHead(ref);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (head.sha == repo['commit']) {
      await _replaceRepo({...repo, 'checkedAt': now});
      return null;
    }
    final sources = await _fetchSources(ref, head.sha);
    if (sources.isEmpty) throw SourceRepoException(i18n.t('source_repo_err_empty'));
    final sync = await _sync(repo, sources);
    await _replaceRepo({...repo, 'commit': head.sha, 'branch': head.branch, 'updatedAt': now, 'checkedAt': now});
    // 被更新的当前源重新初始化；脚本种类变化（例如旧版听友FM 被选成了音乐源）时归位。
    reconcileApiSources(reload: sync.updated);
    return sync;
  } finally {
    _setBusy(repoId, false);
  }
}

Future<void> _replaceRepo(Map<String, dynamic> repo) =>
    _saveRepos([for (final r in sourceRepoList.value) r['id'] == repo['id'] ? repo : r]);

/// 删除仓库及其导入的全部源、主题与均衡器。
Future<void> removeSourceRepo(String repoId) async {
  final ids = [
    for (final a in user_api.state.list)
      if (a['repo'] == repoId) a['id'] as String,
  ];
  if (ids.isNotEmpty) {
    await removeUserApi([...ids]);
    reconcileApiSources();
  }
  try {
    await removeRepoEqualizers(repoId);
    await removeRepoThemes(repoId);
  } catch (e) {
    logger.log.warn('source repo: remove extra scripts failed: $e');
  }
  await _saveRepos([for (final r in sourceRepoList.value) if (r['id'] != repoId) r]);
}

/// 用户删掉了仓库里的主题或均衡器（[key] 为 `theme/<目录>` 或 `equalizer/<目录>`）：之后更新不再导入。
Future<void> excludeRepoScript(String repoId, String key) async {
  await initSourceRepos();
  final repo = sourceRepoList.value.where((r) => r['id'] == repoId).firstOrNull;
  if (repo == null) return;
  final excluded = {...(repo['excluded'] as List? ?? const []).map((e) => e.toString()), key};
  await _replaceRepo({...repo, 'excluded': excluded.toList()});
}

/// 仓库导入的全部脚本数（自定义源、主题与均衡器），删除仓库前的提示用。
int repoScriptTotal(String repoId) => repoSourceCount(repoId) + repoThemeCount(repoId) + repoEqualizerCount(repoId);

Map<String, dynamic>? sourceRepoOf(String? repoId) =>
    repoId == null ? null : sourceRepoList.value.where((r) => r['id'] == repoId).firstOrNull;

/// 是否为官方仓库（muselo-source）。
bool isOfficialSourceRepo(Map<String, dynamic> repo) =>
    refOf(repo).url.toLowerCase() == parseRepoUrl(officialSourceRepoUrl)!.url.toLowerCase();

bool get officialSourceRepoSubscribed => sourceRepoList.value.any(isOfficialSourceRepo);

/// 用户单独删除了仓库里的某个源：记下目录，之后更新时不再导入它。
Future<void> excludeRepoSource(Map<String, dynamic> api) async {
  final repoId = api['repo'];
  final dir = api['repoDir']?.toString();
  if (repoId == null || dir == null) return;
  final repo = sourceRepoList.value.where((r) => r['id'] == repoId).firstOrNull;
  if (repo == null) return;
  final excluded = {...(repo['excluded'] as List? ?? const []).map((e) => e.toString()), dir};
  await _replaceRepo({...repo, 'excluded': excluded.toList()});
}

int repoSourceCount(String repoId) => user_api.state.list.where((a) => a['repo'] == repoId).length;

/// 是否显示首次启动的源仓库引导：还没有任何源和仓库，且引导从未完成或跳过。
/// 已有源的用户不打扰。
Future<bool> shouldShowSourceRepoGuide() async {
  await initSourceRepos();
  if (sourceRepoList.value.isNotEmpty || user_api.state.list.isNotEmpty) return false;
  return await data.getSourceRepoGuideDone() == null;
}

/// 引导完成或被跳过：记下来，之后不再显示，用户删除官方仓库后也不会被加回来。
Future<void> markSourceRepoGuideDone() => data.saveSourceRepoGuideDone(parseRepoUrl(officialSourceRepoUrl)!.url);

/// 把音乐源切换到 [id] 并等待初始化结果；失败时带上源返回的错误信息。
Future<({bool ok, String message})> tryActivateUserApi(String id) async {
  // 已是当前源且初始化成功时，setApiSource 不会重新初始化，直接返回。
  if (settingState.setting['common.apiSource'] == id && legacyTruthy(user_api.state.status.status)) {
    return (ok: true, message: '');
  }
  final ok = await _tryActivate(id);
  final status = user_api.state.status;
  final message = ok || settingState.setting['common.apiSource'] != id ? '' : (status.message?.toString() ?? '');
  return (ok: ok, message: message == 'initing' ? '' : message);
}

/// 依次初始化 [ids]，停在第一个成功的源上并返回它的 id；都失败返回 null。
Future<String?> autoActivateUserApi(List<String> ids, {void Function(String id)? onTry}) async {
  for (final id in ids) {
    onTry?.call(id);
    if (await _tryActivate(id)) return id;
  }
  return null;
}

/// 检查更新后的提示：已是最新，或新增、更新、移除了多少个脚本。
String repoSyncMessage(Map<String, dynamic> repo, RepoSyncResult? sync) {
  final name = refOf(repo).fullName;
  if (sync == null || !sync.changed) return i18n.t('source_repo_up_to_date', {'name': name});
  return i18n.t('source_repo_updated', {
    'name': name,
    'added': '${sync.addedCount}',
    'updated': '${sync.updatedCount}',
    'removed': '${sync.removedCount}',
  });
}

/// 仓库操作失败时给用户看的原因：[SourceRepoException] 的本地化说明可以展示，
/// 但去掉末尾括号里的 HTTP 状态码等技术细节（原文已写入日志）；其他异常给出通用说明。
String sourceRepoErrorText(Object e) {
  if (e is SourceRepoException) return e.message.replaceFirst(RegExp(r'\s*\([^()]*\)$'), '');
  return i18n.t('source_repo_err_generic');
}

/// 启动后在后台检查超过 12 小时未检查的仓库，有变化时静默更新并提示。
void scheduleSourceRepoAutoUpdate() {
  Timer(const Duration(seconds: 3), () async {
    await initSourceRepos();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final repo in [...sourceRepoList.value]) {
      final checked = (repo['checkedAt'] as num?)?.toInt() ?? 0;
      if (now - checked < _autoCheckInterval.inMilliseconds) continue;
      try {
        final sync = await updateSourceRepo(repo['id'] as String);
        if (sync != null && sync.changed) toast(repoSyncMessage(repo, sync));
      } catch (e) {
        logger.log.warn('source repo auto update failed: ${refOf(repo).fullName}: $e');
      }
    }
  });
}
