import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';

import '../config/constant.dart';
import 'fs.dart';
import 'native_modules/utils.dart';
import 'request.dart';

/// 更新检测默认读取 GitHub 仓库的最新 Release（[updateRepoUrl]）；构建时仍可用
/// MUSELO_UPDATE_MANIFEST_URL 指定独立的 HTTPS 清单覆盖它。
const updateManifestUrl = String.fromEnvironment('MUSELO_UPDATE_MANIFEST_URL');
const updateRepoUrl = 'https://github.com/veficos/muselo.git';
const _updateRepo = 'veficos/muselo';
const isUpdateConfigured = true;

/// 项目主页与 Release 页（关于页、iOS 手动更新用）。
const projectHomeUrl = 'https://github.com/$_updateRepo';
const projectIssuesUrl = '$projectHomeUrl/issues';
String releasePageUrl() => (_release?['page'] as String?) ?? '$projectHomeUrl/releases/latest';
const _abis = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86', 'universal'];
Map<String, dynamic>? _release;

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

/// 把 GitHub「latest release」接口的返回转成与发布清单相同的结构：tag 去掉前缀 v 作为版本号，
/// 按文件名里的 ABI 归类 APK（没有 ABI 的 APK 记为 universal），资产自带的 sha256 digest 用于校验。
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

Future<void> updateApp() async {
  if (_apkSavePath == null) throw Exception('apk Save Path is null');
  await installApk(_apkSavePath!, appProviderName);
}
