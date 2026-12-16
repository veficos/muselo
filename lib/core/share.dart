import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../lang/i18n.dart';
import '../models/types.dart';
import '../store/setting/state.dart';
import '../utils/log.dart';
import '../utils/native_modules/utils.dart' as native_utils;
import '../utils/tools.dart';
import 'cloud/library.dart' show cloudMetaOf, cloudDownloadedPath;
import 'online_download.dart' show onlineDownloadedPath;

/// 本机已有的音乐文件路径：本地音乐取其源文件，网盘与在线歌曲取已下载/缓存到本机的文件；
/// 没有对应本机文件（或文件已被删除）时返回 null。
Future<String?> localMusicFilePath(MusicInfo musicInfo) async {
  // 本地音乐：直接是设备上的文件
  if (musicInfo.source == 'local') {
    final path = musicInfo.meta['filePath']?.toString() ?? '';
    if (path.isNotEmpty && await File(path).exists()) return path;
    return null;
  }
  // 网盘歌曲：已下载到本机的文件
  final cloud = cloudMetaOf(musicInfo);
  if (cloud != null) {
    return cloudDownloadedPath(cloud['account'] as String, cloud['file'] as String);
  }
  // 在线歌曲：已下载到本机的文件
  return onlineDownloadedPath(musicInfo);
}

const _audioMimeTypes = {
  'mp3': 'audio/mpeg',
  'flac': 'audio/flac',
  'm4a': 'audio/mp4',
  'aac': 'audio/aac',
  'ogg': 'audio/ogg',
  'opus': 'audio/ogg',
  'wav': 'audio/wav',
  'ape': 'audio/x-ape',
  'wma': 'audio/x-ms-wma',
};

/// 把文件复制到临时分享目录，文件名用「歌名 - 歌手.扩展名」，返回副本路径。
///
/// 直接分享原文件会暴露其所在路径，且安卓的 FileProvider 只对外开放缓存目录；
/// 复制到临时目录既能得到可读的文件名，又能统一两端的分享路径。
Future<String> _stageForShare(String sourcePath, MusicInfo musicInfo) async {
  final ext = p.extension(sourcePath);
  final format = settingState.setting['download.fileName']?.toString() ?? '歌名 - 歌手';
  final rawName = musicInfo.singer.isEmpty ? musicInfo.name : formatMusicName(format, musicInfo.name, musicInfo.singer);
  final safe = rawName.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  final baseName = (safe.isEmpty ? musicInfo.id : safe);
  final dir = Directory(p.join((await getTemporaryDirectory()).path, 'share'));
  // 旧的分享副本可能占用空间，先清掉再放新文件
  if (await dir.exists()) {
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // 忽略：仍可能有系统分享组件在读取旧文件
    }
  }
  await dir.create(recursive: true);
  final target = File(p.join(dir.path, '$baseName$ext'));
  await File(sourcePath).copy(target.path);
  return target.path;
}

/// 分享一首歌。按「分享方式」设置：
/// - file：把本机已有的音乐文件直接分享给对方；本机没有该文件时回退到系统文本分享；
/// - system：分享歌名与详情页链接（文本）；
/// - clipboard：复制歌名到剪贴板。
Future<void> shareMusicInfo(MusicInfo musicInfo) async {
  final shareType = settingState.setting['common.shareType'];
  final downloadFileName = settingState.setting['download.fileName'] as String;
  if (shareType == 'file') {
    try {
      final path = await localMusicFilePath(musicInfo);
      if (path != null) {
        final staged = await _stageForShare(path, musicInfo);
        final ext = p.extension(staged).replaceFirst('.', '').toLowerCase();
        await native_utils.shareFiles(
          [staged],
          mimeType: _audioMimeTypes[ext] ?? 'audio/*',
          dialogTitle: i18n.t('share_card_title_music', {'name': musicInfo.name}),
        );
        return;
      }
    } catch (e) {
      log.warn('[分享] 分享文件失败，回退到文本分享：$e');
    }
    // 没有本机文件或分享文件失败：回退到系统文本分享
    shareMusic('system', downloadFileName, musicInfo);
    return;
  }
  shareMusic(shareType, downloadFileName, musicInfo);
}
