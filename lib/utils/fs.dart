import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'native_modules/file_system.dart' as native;
import 'java_utf8.dart';
import 'legacy_undefined.dart' show legacyNullish;
import 'legacy_string.dart' show legacyString;
import 'legacy_type_error.dart';
import 'native_modules/download.dart' as native_download;
import 'package:flutter/services.dart' show MissingPluginException;

import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart' as file_picker;

bool isContentUri(String path) => path.startsWith('content://');

String joinPath(String parent, String name) => isContentUri(parent)
    ? Uri.parse(parent).replace(pathSegments: [...Uri.parse(parent).pathSegments, name]).toString()
    : '$parent/$name';

String? audioMimeType(String name) => const <String, String>{
  'mp3': 'audio/mpeg', 'flac': 'audio/flac', 'wav': 'audio/wav',
  'm4a': 'audio/mp4', 'aac': 'audio/aac', 'ogg': 'audio/ogg',
  'opus': 'audio/opus', 'oga': 'audio/ogg', 'ape': 'audio/x-ape',
  'wma': 'audio/x-ms-wma', 'alac': 'audio/alac', 'aif': 'audio/aiff',
  'aiff': 'audio/aiff', 'dsf': 'audio/x-dsf', 'dff': 'audio/x-dff',
}[extname(name).toLowerCase()];

String extname(dynamic name) {
  if (legacyNullish(name)) {
    throw LegacyTypeError("Cannot read property 'lastIndexOf' of ${legacyString(name)}");
  }
  if (name is List) {
    if (name.lastIndexOf('.') > 0) throw LegacyTypeError('undefined is not a function');
    return '';
  }
  if (name is! String) throw LegacyTypeError('undefined is not a function');
  return name.lastIndexOf('.') > 0 ? name.substring(name.lastIndexOf('.') + 1) : '';
}

late String temporaryDirectoryPath;
late String privateStorageDirectoryPath;
String externalStorageDirectoryPath = '/storage/emulated/0';

Future<void> initFsPaths() async {
  temporaryDirectoryPath = (await getTemporaryDirectory()).path;
  final documents = (await getApplicationDocumentsDirectory()).path;
  privateStorageDirectoryPath = Platform.isAndroid
      ? (await getApplicationSupportDirectory()).path
      : documents;
  if (documents != privateStorageDirectoryPath) {
    for (final name in ['theme_images', 'TrackPlayerCache']) {
      await _movePrivateFiles(Directory('$documents/$name'), Directory('$privateStorageDirectoryPath/$name'));
    }
  }
  if (Platform.isIOS) {
    externalStorageDirectoryPath = documents;
    return;
  }
  try {
    final ext = await getExternalStorageDirectory();
    if (ext != null) {
      final idx = ext.path.indexOf('/Android/');
      if (idx > 0) externalStorageDirectoryPath = ext.path.substring(0, idx);
    }
  } catch (_) {}
}

final _iosDocumentsPrefix = RegExp(r'^.*/Containers/Data/Application/[^/]+/Documents(?=/|$)');

/// iOS 更新或重装后应用容器路径会变化：把旧容器 Documents 下的路径映射到 [documents]。
/// 其他路径原样返回。
String rebaseIosDocumentsPath(String path, String documents) {
  final match = _iosDocumentsPrefix.firstMatch(path);
  if (match == null || path.startsWith(documents)) return path;
  return '$documents${path.substring(match.end)}';
}

/// 当前平台下本地歌曲路径的实际位置（仅 iOS 需要重映射）。
String currentLocalPath(String path) =>
    Platform.isIOS ? rebaseIosDocumentsPath(path, externalStorageDirectoryPath) : path;

Future<void> _movePrivateFiles(Directory source, Directory destination) async {
  if (!await source.exists()) return;
  if (!await destination.exists()) {
    await source.rename(destination.path);
    return;
  }
  await for (final entry in source.list(followLinks: false)) {
    final target = '${destination.path}/${entry.uri.pathSegments.where((p) => p.isNotEmpty).last}';
    if (entry is Directory) {
      await _movePrivateFiles(entry, Directory(target));
    } else if (entry is File && !await FileSystemEntity.isFile(target) && !await Directory(target).exists()) {
      await entry.rename(target);
    }
  }
  if (await source.list().isEmpty) await source.delete();
}

class FileType {
  final dynamic name;
  final String path;
  final bool isDirectory;
  final bool isFile;
  final int size;
  final int lastModified;
  final String? mimeType;
  final bool canRead;
  factory FileType.fromMap(Map<String, dynamic> value) => FileType(
    name: value['name'],
    path: value['path'] as String,
    isDirectory: value['isDirectory'] == true,
    isFile: value['isFile'] == true,
    size: (value['size'] as num?)?.toInt() ?? 0,
    lastModified: (value['lastModified'] as num?)?.toInt() ?? 0,
    mimeType: value['mimeType'] as String?,
    canRead: value['canRead'] == true,
  );
  FileType({required this.name, required this.path, required this.isDirectory, required this.isFile, required this.size, required this.lastModified, this.mimeType, this.canRead = true});
}

Future<List<FileType>> readDir(String path) async {
  if (Platform.isAndroid || isContentUri(path)) return (await native.readDir(path)).map(FileType.fromMap).toList();
  final dir = Directory(path);
  final result = <FileType>[];
  await for (final e in dir.list(followLinks: false)) {
    try {
      final st = await e.stat();
      result.add(FileType(
        name: e.uri.pathSegments.where((s) => s.isNotEmpty).last,
        path: e.path,
        isDirectory: st.type == FileSystemEntityType.directory,
        isFile: st.type == FileSystemEntityType.file,
        size: st.type == FileSystemEntityType.file ? st.size : 0,
        lastModified: st.modified.millisecondsSinceEpoch,
        mimeType: st.type == FileSystemEntityType.file ? audioMimeType(e.path) : null,
      ));
    } catch (_) {}
  }
  return result;
}

Future<void> unlink(String path) async {
  if (isContentUri(path)) return native.unlink(path);
  final t = await FileSystemEntity.type(path);
  if (t == FileSystemEntityType.directory) {
    await Directory(path).delete(recursive: true);
  } else if (t != FileSystemEntityType.notFound) {
    try {
      await File(path).delete();
    } on FileSystemException {
    }
  }
}

Future<void> mkdir(String path) async {
  if (isContentUri(path)) return native.mkdir(path);
  await Directory(path).create(recursive: true);
}

/// Preserve the raw native fields for consumers that only read one property.
Future<Map<String, dynamic>> statInfo(String path) async {
  if (Platform.isAndroid || isContentUri(path)) return native.stat(path);
  final st = await FileStat.stat(path);
  if (st.type == FileSystemEntityType.notFound) throw FileSystemException("File not found", path);
  return {
    'name': path.split('/').last,
    'path': path,
    'isDirectory': st.type == FileSystemEntityType.directory,
    'isFile': st.type == FileSystemEntityType.file,
    'size': st.type == FileSystemEntityType.file ? st.size : 0,
    'lastModified': st.modified.millisecondsSinceEpoch,
    'mimeType': st.type == FileSystemEntityType.file ? audioMimeType(path) : null,
    'canRead': (st.mode & 0x124) != 0,
  };
}

Future<FileType> stat(String path) async => FileType.fromMap(await statInfo(path));

Future<String> readFile(String path, [String encoding = 'utf8']) async {
  final bytes = await readBytes(path);
  if (encoding == 'base64') return base64.encode(bytes);
  return decodeJavaUtf8(bytes);
}

Future<Uint8List> readBytes(String path) => Platform.isAndroid || isContentUri(path)
    ? native.readBytes(path)
    : File(path).readAsBytes();

Future<void> writeBytes(String path, List<int> bytes, {bool append = false}) async {
  if (isContentUri(path)) return native.writeBytes(path, Uint8List.fromList(bytes), append: append);
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes, mode: append ? FileMode.append : FileMode.write);
}

Future<void> moveFile(String fromPath, String toPath) async {
  if (isContentUri(fromPath) || isContentUri(toPath)) return native.copy(fromPath, toPath, move: true);
  if (await FileSystemEntity.isDirectory(fromPath)) {
    await Directory(fromPath).rename(toPath);
  } else {
    await File(fromPath).rename(toPath);
  }
}

Future<List<dynamic>> getExternalStoragePaths() async =>
    Platform.isAndroid ? native.getExternalStoragePaths() : [externalStorageDirectoryPath];

Future<List<String>> getManagedFolders() async => Platform.isAndroid ? native.getManagedFolders() : <String>[];
Future<void> removeManagedFolder(String path) async {
  if (Platform.isAndroid) native.removeManagedFolder(path);
}
Future<FileType?> selectManagedFolder([bool isPersist = false]) async {
  if (!Platform.isAndroid) {
    final dir = await file_picker.FilePicker.platform.getDirectoryPath();
    return dir == null ? null : stat(dir);
  }
  final value = await native.selectManagedFolder(isPersist);
  return value == null ? null : FileType.fromMap(value);
}

Future<Map<String, dynamic>?> selectDocument({List<String>? extTypes, required String toPath}) async {
  if (Platform.isAndroid) return native.openDocument({'extTypes': extTypes, 'toPath': toPath});
  final picked = await file_picker.FilePicker.platform.pickFiles(
    type: extTypes == null || extTypes.isEmpty ? file_picker.FileType.any : file_picker.FileType.custom,
    allowedExtensions: extTypes == null || extTypes.isEmpty ? null : extTypes,
  );
  final source = picked?.files.single.path;
  if (source == null) return null;
  await Directory(toPath).create(recursive: true);
  final target = '$toPath/${source.split(RegExp(r'[\\/]')).last}';
  if (target != source) await File(source).copy(target);
  return {'data': target};
}

Future<String> gzipString(String data, [String encoding = 'utf8']) async => base64.encode(gzip.encode(utf8.encode(data)));
Future<String> unGzipString(String data, [String encoding = 'utf8']) async => utf8.decode(gzip.decode(base64.decode(data)));

Future<bool> existsFile(String path) async => Platform.isAndroid || isContentUri(path)
    ? native.exists(path)
    : await FileSystemEntity.type(path) != FileSystemEntityType.notFound;

Future<void> rename(String path, String name) async {
  if (isContentUri(path)) return native.rename(path, name);
  final dir = path.substring(0, path.lastIndexOf('/'));
  await FileSystemEntity.type(path) == FileSystemEntityType.directory ? await Directory(path).rename('$dir/$name') : await File(path).rename('$dir/$name');
}

Future<void> writeFile(String path, String data, [String encoding = 'utf8']) =>
    writeBytes(path, encoding == 'base64' ? base64.decode(data) : utf8.encode(data));

Future<void> appendFile(String path, String data, [String encoding = 'utf8']) =>
    writeBytes(path, encoding == 'base64' ? base64.decode(data) : utf8.encode(data), append: true);

/// 下载文件（对应 RNFS.downloadFile）
class DownloadJob {
  final Future<int> promise;
  final void Function() cancel;
  DownloadJob(this.promise, this.cancel);
}

DownloadJob downloadFile(String url, String path, {
  Map<String, String>? headers,
  void Function(int received, int total)? onProgress,
  int connectionTimeout = 5000,
  int readTimeout = 15000,
}) {
  final requestHeaders = headers ?? {'User-Agent': 'Mozilla/5.0 (Linux; Android 10; Pixel 3) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/79.0.3945.79 Mobile Safari/537.36'};
  final connectMs = connectionTimeout == 0 ? 5000 : connectionTimeout;
  final readMs = readTimeout == 0 ? 15000 : readTimeout;
  final nativeJob = native_download.downloadFile(url, path,
    headers: requestHeaders, connectionTimeout: connectMs, readTimeout: readMs,
    onProgress: onProgress);
  DownloadJob? fallback;
  var cancelled = false;
  Future<int> run() async {
    try {
      return await nativeJob.promise;
    } on MissingPluginException {
      if (Platform.isAndroid) rethrow;
      final job = _downloadFileDart(url, path, requestHeaders, onProgress, connectMs, readMs);
      fallback = job;
      if (cancelled) job.cancel();
      return await job.promise;
    }
  }
  return DownloadJob(run(), () {
    cancelled = true;
    if (fallback case final job?) {
      job.cancel();
    } else {
      nativeJob.cancel();
    }
  });
}

DownloadJob _downloadFileDart(String url, String path, Map<String, String> headers,
    void Function(int received, int total)? onProgress, int connectMs, int readMs) {
  final client = HttpClient();
  var cancelled = false;
  Future<int> run() async {
    try {
      if (connectMs < 0 || readMs < 0) throw ArgumentError('Timeout must not be negative');
      client.connectionTimeout = Duration(milliseconds: connectMs);
      final req = await client.getUrl(Uri.parse(url));
      headers.forEach((key, value) => req.headers.set(key, value));
      final timeout = Duration(milliseconds: readMs);
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) return resp.statusCode;
      final destination = path.startsWith('file://') ? path.substring(7) : path;
      final file = await File(destination).open(mode: FileMode.write);
      var received = 0;
      try {
        await for (final chunk in resp.timeout(timeout)) {
          if (cancelled) throw Exception('Download has been aborted');
          received += chunk.length;
          onProgress?.call(received, resp.contentLength);
          await file.writeFrom(chunk);
        }
      } finally {
        await file.close();
      }
      return resp.statusCode;
    } finally {
      client.close(force: true);
    }
  }
  return DownloadJob(run(), () => cancelled = true);
}
