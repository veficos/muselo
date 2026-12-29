import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';

import '../config/constant.dart';
import 'fs.dart';
import 'native_modules/utils.dart';
import 'request.dart';

// 应用内更新：检查新版本、下载与校验 APK、交给原生安装。
// 默认数据源是 GitHub 仓库的 latest Release；构建时可用 --dart-define 指定自有清单覆盖。

/// 独立更新清单的 HTTPS 地址（--dart-define=MUSELO_UPDATE_MANIFEST_URL）；为空时改读 GitHub Release。
const updateManifestUrl = String.fromEnvironment('MUSELO_UPDATE_MANIFEST_URL');
const updateRepoUrl = 'https://github.com/veficos/muselo.git';
const _updateRepo = 'veficos/muselo';
const isUpdateConfigured = true;

/// 项目主页，关于页与 iOS 手动更新会引用。
const projectHomeUrl = 'https://github.com/$_updateRepo';
const projectIssuesUrl = '$projectHomeUrl/issues';
/// 最近一次检测到的 Release 页面；尚未检测时回落到 releases/latest。
String releasePageUrl() => (_release?['page'] as String?) ?? '$projectHomeUrl/releases/latest';
// 按优先级排列，_getTargetAbi 取设备支持的第一个；universal 必须放最后作兜底。
const _abis = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86', 'universal'];
Map<String, dynamic>? _release;

/// 校验并返回自有发布清单：product 必须是 muselo，且每个下载资产都要有 HTTPS 地址和 64 位十六进制 sha256。
/// 不合规时抛 [FormatException]。
Map<String, dynamic> parseReleaseManifest(dynamic value) {
  if (value is! Map || value['product'] != 'muselo' ||
      value['version'] is! String || value['downloads'] is! Map) {
    throw const FormatException('Expected a Flutter release manifest');
  }
  final downloads = value['downloads'] as Map;
  if (downloads.isEmpty) throw const FormatException('No Flutter release assets');
  for (final asset in downloads.values) {
    if (asset is! Map || asset['url'] is! String || asset['sha256'] is! String) {
      throw const FormatException('Invalid release asset');
    }
    final uri = Uri.tryParse(asset['url'] as String);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(asset['sha256'] as String)) {
      throw const FormatException('Release assets require HTTPS and SHA-256');
    }
  }
  return Map<String, dynamic>.from(value);
}

Future<dynamic> _request(String url, [int retryNum = 0, Map<String, String>? headers]) async {
  try {
    final resp = await httpFetch(url, RequestOptions(timeout: 10000, headers: headers)).promise;
    if (resp.statusCode != 200) throw Exception(resp.statusMessage.isEmpty ? '${resp.statusCode}' : resp.statusMessage);
    final body = resp.body;
    return body is String ? jsonDecode(body) : body;
  } catch (err) {
    if (++retryNum >= 3) rethrow;
    return _request(url, retryNum, headers);
  }
}

/// 把 GitHub「latest release」接口返回转换成与 [parseReleaseManifest] 相同的结构。
///
/// tag 去掉前缀 v 作为版本号；只收 .apk 资产，按文件名中的 ABI 归类（不含 ABI 的记为 universal，
/// 同一 ABI 只取第一个）；资产自带的 `sha256:` digest 作为校验值，缺失时下载后不校验。
Map<String, dynamic> parseGithubRelease(dynamic value) {
  if (value is! Map || value['tag_name'] is! String) throw const FormatException('Expected a GitHub release');
  final version = (value['tag_name'] as String).replaceFirst(RegExp(r'^[vV]'), '');
  final downloads = <String, Map<String, dynamic>>{};
  for (final asset in (value['assets'] is List ? value['assets'] as List : const [])) {
    if (asset is! Map) continue;
    final name = asset['name'];
    final url = asset['browser_download_url'];
    if (name is! String || url is! String || !name.toLowerCase().endsWith('.apk')) continue;
    final digest = asset['digest'];
    final sha = digest is String && digest.startsWith('sha256:') ? digest.substring(7) : null;
    final abi = _abis.firstWhere((a) => a != 'universal' && name.contains(a), orElse: () => 'universal');
    downloads.putIfAbsent(abi, () => {'url': url, 'sha256': ?sha});
  }
  return {
    'product': 'muselo',
    'version': version,
    'desc': value['body'] is String ? value['body'] : '',
    'history': const [],
    'downloads': downloads,
    'page': value['html_url'] is String ? value['html_url'] : '$projectHomeUrl/releases/latest',
  };
}

/// 拉取最新版本信息并缓存，供 [downloadNewVersion] 与 [releasePageUrl] 使用。
/// 请求失败最多重试 3 次；自定义清单地址必须是 HTTPS。
Future<Map<String, dynamic>> getVersionInfo([int index = 0]) async {
  if (updateManifestUrl.isEmpty) {
    final info = parseGithubRelease(await _request('https://api.github.com/repos/$_updateRepo/releases/latest', 0,
        {'Accept': 'application/vnd.github+json'}));
    _release = info;
    return info;
  }
  final uri = Uri.parse(updateManifestUrl);
  if (uri.scheme != 'https' || uri.host.isEmpty) throw const FormatException('Update manifest requires HTTPS');
  final info = parseReleaseManifest(await _request(updateManifestUrl));
  _release = info;
  return info;
}

Future<String> _getTargetAbi() async {
  final supportedAbis = await getSupportedAbis();
  for (final abi in _abis) {
    if (supportedAbis.contains(abi)) return abi;
  }
  return _abis.last;
}

DownloadJob? _downloadJob;
String? _apkSavePath;

/// 下载 [version] 对应当前设备 ABI 的 APK（无匹配则用 universal），校验 sha256 后立即拉起安装。
///
/// 缓存的版本与 [version] 不一致时抛错，要求重新检测，避免装到与提示不符的包。同一时间只保留一个下载任务，
/// 新调用会取消旧的。[onDownload] 的参数顺序是 (total, current)。校验失败会删除已下载文件。
Future<void> downloadNewVersion(String version, [void Function(int total, int current)? onDownload]) async {
  final abi = await _getTargetAbi();
  final release = _release ?? await getVersionInfo();
  if (release['version'] != version) throw StateError('Release version changed; check for updates again');
  final downloads = release['downloads'] as Map;
  final asset = (downloads[abi] ?? downloads['universal']) as Map?;
  if (asset == null) throw StateError('No compatible Flutter APK');
  final url = asset['url'] as String;
  final savePath = '$temporaryDirectoryPath/muselo.apk';
  _downloadJob?.cancel();
  _apkSavePath = null;
  onDownload?.call(0, 0);
  final job = downloadFile(url, savePath, onProgress: (received, total) => onDownload?.call(total, received));
  _downloadJob = job;
  final code = await job.promise;
  if (code < 200 || code >= 300) throw Exception('Download failed: $code');
  final expected = asset['sha256'] as String?;
  final digest = expected == null ? null : await sha256.bind(File(savePath).openRead()).first;
  if (expected != null && digest.toString() != expected.toLowerCase()) {
    await unlink(savePath);
    throw const FormatException('Downloaded APK checksum mismatch');
  }
  _apkSavePath = savePath;
  await updateApp();
}

/// 安装最近一次下载并校验通过的 APK；没有可用安装包时抛错。
Future<void> updateApp() async {
  if (_apkSavePath == null) throw Exception('apk Save Path is null');
  await installApk(_apkSavePath!, appProviderName);
}
