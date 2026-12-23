import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../fs.dart' show temporaryDirectoryPath;

/// 应用缓存（Android 的内部与外部 cache 目录）。其他平台的临时目录是系统共享的（如 Linux 的 /tmp），
/// 不计入也不清理。
Future<List<Directory>> _cacheDirs() async {
  if (!Platform.isAndroid) return const [];
  return [
    Directory(temporaryDirectoryPath),
    ...?await getExternalCacheDirectories().catchError((_) => null),
  ];
}

Future<int> getAppCacheSize() async {
  var size = 0;
  for (final dir in await _cacheDirs()) {
    if (!await dir.exists()) continue;
    await for (final e in dir.list(recursive: true, followLinks: false).handleError((_) {})) {
      if (e is File) size += await e.length().catchError((_) => 0);
    }
  }
  return size;
}

/// 删除缓存目录里的内容（目录本身保留）。
Future<void> clearAppCache() async {
  for (final dir in await _cacheDirs()) {
    if (!await dir.exists()) continue;
    await for (final e in dir.list(followLinks: false).handleError((_) {})) {
      await e.delete(recursive: true).catchError((_) => e);
    }
  }
}
