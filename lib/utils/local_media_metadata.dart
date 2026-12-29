import 'dart:io';

import 'audio_tag_writer.dart';
import 'audio_tags.dart';
import 'fs.dart';
import 'native_modules/file_system.dart' as native;

// 本地歌曲元数据（标签、歌词、封面）的读写入口，基于纯 Dart 的 audio_tags / audio_tag_writer。

/// 要写入的元数据：{name, singer, albumName}。
typedef MusicMetadata = Map<String, dynamic>;

/// 读出的完整元数据：{type, bitrate, interval, size, ext, albumName, singer, name}。
typedef MusicMetadataFull = Map<String, dynamic>;

// 按文件串行化写入，避免并发写同一文件时互相覆盖。
final Map<String, Future<void>> _writeQueue = {};
Future<void> _waitQueuePromise(String key, Future<void> Function() run) {
  final prev = _writeQueue[key] ?? Future<void>.value();
  late final Future<void> task;
  task = prev.whenComplete(run).whenComplete(() {
    if (identical(_writeQueue[key], task)) _writeQueue.remove(key);
  });
  _writeQueue[key] = task;
  return task;
}

String _baseName(String filePath) {
  final name = filePath.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

int _tempId = 0;

// Android 的 content:// 文件先由原生流式复制到缓存目录，再用 Dart 读写标签，[writeBack] 时写完复制回原文档；
// 普通路径直接操作。
Future<T> _withLocalFile<T>(String filePath, Future<T> Function(String path) run,
    {bool writeBack = false}) async {
  if (!isContentUri(filePath)) return run(filePath);
  final name = filePath.split('/').last;
  final dot = name.lastIndexOf('.');
  final temp = '$temporaryDirectoryPath/media-tags-${++_tempId}${dot > 0 ? name.substring(dot) : ''}';
  await native.copy(filePath, temp);
  try {
    final result = await run(temp);
    if (writeBack) await native.copy(temp, filePath);
    return result;
  } finally {
    try {
      await File(temp).delete();
    } on FileSystemException {
      // 临时文件已不存在，忽略。
    }
  }
}

/// 读取元数据；没有标题时用不带扩展名的文件名。
Future<MusicMetadataFull?> readMetadata(String filePath) async {
  final size = (await statInfo(filePath))['size'];
  final tags = await _withLocalFile(filePath, readAudioTags);
  return {
    'name': tags.title.isEmpty ? _baseName(filePath) : tags.title,
    'singer': tags.artist.replaceAll('\u0000', '、'),
    'albumName': tags.album,
    'interval': tags.duration,
    'bitrate': tags.bitrate > 0 ? '${tags.bitrate}' : '',
    'type': tags.type,
    'ext': extname(filePath.split(RegExp(r'[\\/]')).last),
    'size': (size is num ? size : 0).toDouble(),
  };
}

Future<void> _write(String filePath, Future<void> Function(String path) run) =>
    _waitQueuePromise(filePath, () => _withLocalFile(filePath, run, writeBack: true));

/// 写入标题、歌手、专辑；[isOverwrite] 为 true 时同时删除原有的歌词与封面。
Future<void> writeMetadata(
  String filePath,
  MusicMetadata metadata, [
  bool isOverwrite = false,
]) {
  return _write(filePath, (path) => writeAudioTags(path,
      title: '${metadata['name'] ?? ''}',
      artist: '${metadata['singer'] ?? ''}',
      album: '${metadata['albumName'] ?? ''}',
      lyrics: isOverwrite ? '' : null,
      removePicture: isOverwrite));
}

/// 用 [picPath] 的图片替换文件中的全部内嵌图片；[picPath] 为空时删除封面。
Future<void> writePic(String filePath, String picPath) {
  return _write(filePath, (path) async {
    if (picPath.isEmpty) return writeAudioTags(path, removePicture: true);
    final bytes = await readBytes(picPath);
    await writeAudioTags(path, picture: bytes, removePicture: true);
  });
}

/// 读取歌词：[isReadLrcFile] 为 true 时优先读同名 .lrc 文件，读不到或为空再用内嵌歌词。
Future<String> readLyric(String filePath, [bool isReadLrcFile = true]) async {
  if (isReadLrcFile) {
    final dot = filePath.lastIndexOf('.');
    final lrc = '${dot > 0 ? filePath.substring(0, dot) : filePath}.lrc';
    try {
      if (await existsFile(lrc)) {
        final text = decodeUnknownText(await readBytes(lrc));
        if (text.isNotEmpty) return text;
      }
    } catch (_) {
      // 读不到歌词文件时回退到内嵌歌词。
    }
  }
  return (await _withLocalFile(filePath, readAudioTags)).lyrics;
}

/// 写入内嵌歌词；传空串删除。
Future<void> writeLyric(String filePath, String lyric) {
  return _write(filePath, (path) => writeAudioTags(path, lyrics: lyric));
}

bool _cleared = false;
String get _picCachePath => '$temporaryDirectoryPath/local-media-metadata';

/// 列出目录中的音频文件（按 MIME 判断，另外放行 .ogg）。不递归。
Future<List<FileType>> scanAudioFiles(String dirPath) async {
  final files = await readDir(dirPath);
  return files.where((file) {
    if (file.mimeType?.startsWith('audio/') ?? false) return true;
    if (extname(file.name ?? '') == 'ogg') return true;
    return false;
  }).toList();
}

Future<void> _clearPicCache() async {
  await unlink(_picCachePath);
  _cleared = true;
}

/// 把内嵌封面导出到临时缓存目录并返回路径；没有封面返回空串。
/// 每次运行首次调用时清空旧的封面缓存。
Future<String> readPic(String filePath) async {
  if (!_cleared) await _clearPicCache();
  final tags = await _withLocalFile(filePath, readAudioTags);
  final pic = tags.picture;
  if (pic == null || pic.isEmpty) return '';
  final ext = tags.pictureMime.contains('png') ? 'png' : 'jpg';
  final file = File('$_picCachePath/${_baseName(filePath)}.$ext');
  await file.parent.create(recursive: true);
  await file.writeAsBytes(pic);
  return file.path;
}
