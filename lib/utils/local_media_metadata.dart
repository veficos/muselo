import 'dart:io';

import 'audio_tag_writer.dart';
import 'audio_tags.dart';
import 'fs.dart';
import 'native_modules/file_system.dart' as native;

typedef MusicMetadata = Map<String, dynamic>;

/// MusicMetadataFull {type, bitrate, interval, size, ext, albumName, singer, name}
typedef MusicMetadataFull = Map<String, dynamic>;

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

/// Android 的 content:// 文件先由原生流式复制到缓存目录，再用 Dart 读写标签；
/// 写入后复制回原文档。普通路径直接操作。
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
      // 临时文件已不存在
    }
  }
}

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

/// isOverwrite 时丢弃原有的歌词与封面，只保留新的标题、歌手、专辑。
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

/// picPath 为空时删除封面。
Future<void> writePic(String filePath, String picPath) {
  return _write(filePath, (path) async {
    if (picPath.isEmpty) return writeAudioTags(path, removePicture: true);
    final bytes = await readBytes(picPath);
    await writeAudioTags(path, picture: bytes, removePicture: true);
  });
}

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
      // 读不到歌词文件时回退内嵌歌词
    }
  }
  return (await _withLocalFile(filePath, readAudioTags)).lyrics;
}

Future<void> writeLyric(String filePath, String lyric) {
  return _write(filePath, (path) => writeAudioTags(path, lyrics: lyric));
}

bool _cleared = false;
String get _picCachePath => '$temporaryDirectoryPath/local-media-metadata';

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
