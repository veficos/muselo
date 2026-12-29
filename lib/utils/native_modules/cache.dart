import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../fs.dart' show temporaryDirectoryPath;

// 应用缓存目录：仅 Android 的内部与外部 cache 目录。其他平台的临时目录是系统共享的（如 Linux 的 /tmp），
// 不计入也不清理。
Future<List<Directory>> _cacheDirs() async {
  if (!Platform.isAndroid) return const [];
  return [
    Directory(temporaryDirectoryPath),
    ...?await getExternalCacheDirectories().catchError((_) => null),
  ];
}

/// 应用缓存的总字节数；读取失败的文件忽略。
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

/// 删除缓存目录里的内容（保留目录本身）；删除失败的条目忽略。
Future<void> clearAppCache() async {
  for (final dir in await _cacheDirs()) {
    if (!await dir.exists()) continue;
    await for (final e in dir.list(followLinks: false).handleError((_) {})) {
      await e.delete(recursive: true).catchError((_) => e);
    }
  }
}
