import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'audio_tags.dart';
import 'fs.dart';

class _MetadataMessageCodec extends StandardMessageCodec {
  const _MetadataMessageCodec();

  @override
  dynamic readValueOfType(int type, ReadBuffer buffer) {
    if (type != 7) return super.readValueOfType(type, buffer);
    final bytes = buffer.getUint8List(readSize(buffer));
    final text = utf8.decode(bytes);
    return bytes.length >= 3 &&
            bytes[0] == 0xef &&
            bytes[1] == 0xbb &&
            bytes[2] == 0xbf
        ? '\uFEFF$text'
        : text;
  }
}

const _channel = MethodChannel(
  'com.muselo.app/localMediaMetadata',
  StandardMethodCodec(_MetadataMessageCodec()),
);

/// MusicMetadata {albumName, singer, name}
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

/// 非 Android 平台没有原生元数据通道，改用纯 Dart 标签读取。
bool get _useDartTags => !Platform.isAndroid;

String _baseName(String filePath) {
  final name = filePath.split(RegExp(r'[\\/]')).last;
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

Future<MusicMetadataFull?> _readDartMetadata(String filePath) async {
  final tags = await readAudioTags(filePath);
  return {
    'name': tags.title.isEmpty ? _baseName(filePath) : tags.title,
    'singer': tags.artist,
    'albumName': tags.album,
    'interval': tags.duration,
    'bitrate': tags.bitrate > 0 ? '${tags.bitrate}' : '',
    'type': tags.type,
    'ext': extname(filePath.split(RegExp(r'[\\/]')).last),
    'size': (await File(filePath).length()).toDouble(),
  };
}

Future<MusicMetadataFull?> readMetadata(String filePath) async {
  if (_useDartTags) return _readDartMetadata(filePath);
  final r = await _channel.invokeMethod<dynamic>('readMetadata', [filePath]);
  if (r is Map) return Map<String, dynamic>.from(r);
  return null;
}

Future<void> writeMetadata(
  String filePath,
  MusicMetadata metadata, [
  bool isOverwrite = false,
]) {
  return _waitQueuePromise(filePath, () async {
    await _channel.invokeMethod<void>('writeMetadata', [
      filePath,
      metadata,
      isOverwrite,
    ]);
  });
}

Future<void> writePic(String filePath, String picPath) {
  return _waitQueuePromise(filePath, () async {
    await _channel.invokeMethod<void>('writePic', [filePath, picPath]);
  });
}

Future<String> readLyric(String filePath, [bool isReadLrcFile = true]) async {
  if (_useDartTags) {
    final dot = filePath.lastIndexOf('.');
    final lrc = File('${dot > 0 ? filePath.substring(0, dot) : filePath}.lrc');
    if (isReadLrcFile && await lrc.exists()) {
      try {
        final text = decodeUnknownText(await lrc.readAsBytes());
        if (text.isNotEmpty) return text;
      } on FileSystemException {
        // 读不到歌词文件时回退内嵌歌词
      }
    }
    return (await readAudioTags(filePath)).lyrics;
  }
  return (await _channel.invokeMethod<String>('readLyric', [
        filePath,
        isReadLrcFile,
      ])) ??
      '';
}

Future<void> writeLyric(String filePath, String lyric) {
  return _waitQueuePromise(filePath, () async {
    await _channel.invokeMethod<void>('writeLyric', [filePath, lyric]);
  });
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
  if (_useDartTags) {
    final tags = await readAudioTags(filePath);
    final pic = tags.picture;
    if (pic == null || pic.isEmpty) return '';
    final ext = tags.pictureMime.contains('png') ? 'png' : 'jpg';
    final file = File('$_picCachePath/${_baseName(filePath)}.$ext');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(pic);
    return file.path;
  }
  return (await _channel.invokeMethod<String>('readPic', [
        filePath,
        _picCachePath,
      ])) ??
      '';
}
