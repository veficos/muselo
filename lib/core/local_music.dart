import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../lang/i18n.dart';
import '../models/types.dart';
import '../utils/fs.dart';
import '../utils/local_media_metadata.dart';
import '../utils/log.dart';
import 'common.dart' show checkStoragePermissions;
import 'local_folder_lists.dart' show LocalFolder, localFallbackMusicInfo, localMusicInfo, localScanSkipDirs, scanLocalFolders;

/// 本机上的全部音乐（设置 › 数据与存储 › 本地音乐）：扫描本机存储与应用内下载目录中的音频文件，
/// 按文件夹分组，读取标签得到歌名、歌手、专辑与时长。
///
/// - Android：扫描共享存储（需要「所有文件访问」权限；没有权限时只扫描应用内下载目录），跳过 Android 等系统目录。
/// - iOS：扫描「文件」App 中本应用的文件夹，以及应用内的下载目录。
///
/// 结果只保存在内存里；标签按文件路径与修改时间缓存，重新扫描时只读取新增或改动过的文件。

/// 一个直接包含音频文件的文件夹
class LocalMusicFolder {
  /// 文件夹的绝对路径
  final String path;

  /// 显示名：相对扫描根目录的路径（以「 / 」分隔）；根目录本身用根目录名
  final String label;

  /// 文件夹内（不含子文件夹）的音频文件绝对路径，按文件名排序
  final List<String> files;
  const LocalMusicFolder(this.path, this.label, this.files);
}

/// 扫描根目录
class LocalMusicRoot {
  final String path;
  final String label;
  final Set<String> skipDirs;
  const LocalMusicRoot(this.path, this.label, {this.skipDirs = localScanSkipDirs});
}

/// Android 共享存储根目录下不扫描的文件夹：应用私有数据与系统提示音
const androidSkipRootDirs = {...localScanSkipDirs, 'Android', 'Notifications', 'Ringtones', 'Alarms'};

/// 根目录下的文件夹 → 带显示名的本地音乐文件夹
List<LocalMusicFolder> localMusicFoldersOf(LocalMusicRoot root, List<LocalFolder> folders) => [
  for (final f in folders)
    LocalMusicFolder(
      f.relPath.isEmpty ? root.path : '${root.path}/${f.relPath}',
      f.relPath.isEmpty ? root.label : (root.label.isEmpty ? f.relPath.split('/').join(' / ') : '${root.label} / ${f.relPath.split('/').join(' / ')}'),
      f.files,
    ),
];

/// 按歌名排序（不区分大小写），歌名相同时按歌手
List<MusicInfo> sortLocalSongs(Iterable<MusicInfo> songs) => songs.toList()
  ..sort((a, b) {
    final r = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return r != 0 ? r : a.singer.toLowerCase().compareTo(b.singer.toLowerCase());
  });

class LocalMusicLibrary extends ChangeNotifier {
  LocalMusicLibrary._();
  static final instance = LocalMusicLibrary._();

  /// 是否扫描过（首次进入页面时自动扫描）
  bool loaded = false;

  /// 正在扫描文件夹
  bool scanning = false;

  /// 还在读取标签的歌曲数
  int pendingMetadata = 0;

  /// Android 没有「所有文件访问」权限：只扫描了应用内下载目录
  bool storageDenied = false;

  List<LocalMusicFolder> folders = const [];

  final Map<String, (int, MusicInfo)> _cache = {};
  Future<void>? _running;
  int _generation = 0;

  int get songCount => folders.fold(0, (n, f) => n + f.files.length);

  /// 歌曲信息；标签还没读到时按文件名生成
  MusicInfo infoOf(String path) => _cache[path]?.$2 ?? localFallbackMusicInfo(path);

  /// 全部歌曲（按歌名排序），或 [folder] 中的歌曲（按文件名顺序）
  List<MusicInfo> songs([LocalMusicFolder? folder]) =>
      folder == null ? sortLocalSongs([for (final f in folders) for (final p in f.files) infoOf(p)]) : [for (final p in folder.files) infoOf(p)];

  /// 首次进入时扫描；已扫描过时直接返回
  Future<void> ensureLoaded() => loaded ? Future.value() : scan();

  /// 重新扫描（正在扫描时复用同一次扫描）
  Future<void> scan() => _running ??= _scan().whenComplete(() => _running = null);

  Future<List<LocalMusicRoot>> _roots() async {
    final roots = <LocalMusicRoot>[];
    if (Platform.isAndroid) {
      storageDenied = !await checkStoragePermissions();
      if (!storageDenied) roots.add(LocalMusicRoot(externalStorageDirectoryPath, i18n.t('local_music_storage'), skipDirs: androidSkipRootDirs));
    } else {
      roots.add(LocalMusicRoot(externalStorageDirectoryPath, i18n.t('local_music_files_app')));
    }
    // 网盘与在线歌曲没有存储权限（及 iOS 上）时下载到这里
    roots.add(LocalMusicRoot('${(await getApplicationSupportDirectory()).path}/cloud_downloads', i18n.t('local_music_app_downloads')));
    return roots;
  }

  Future<void> _scan() async {
    final generation = ++_generation;
    scanning = true;
    notifyListeners();
    try {
      final found = <LocalMusicFolder>[];
      for (final root in await _roots()) {
        found.addAll(localMusicFoldersOf(root, await scanLocalFolders(root.path, skipRootDirs: root.skipDirs)));
      }
      folders = found;
      loaded = true;
    } catch (error) {
      log.warn('[本地音乐] 扫描失败：$error');
      loaded = true;
    } finally {
      scanning = false;
      notifyListeners();
    }
    await _readMetadata(generation);
  }

  /// 读取新增或改动过的文件的标签，每读完一批刷新一次界面
  Future<void> _readMetadata(int generation) async {
    final todo = <(String, int)>[];
    final live = <String>{};
    for (final folder in folders) {
      for (final path in folder.files) {
        live.add(path);
        int modified;
        try {
          modified = (await File(path).lastModified()).millisecondsSinceEpoch;
        } catch (_) {
          continue;
        }
        if (_cache[path]?.$1 != modified) todo.add((path, modified));
      }
    }
    _cache.removeWhere((path, _) => !live.contains(path));
    pendingMetadata = todo.length;
    notifyListeners();
    const batch = 8;
    for (var i = 0; i < todo.length; i += batch) {
      if (generation != _generation) return;
      final part = todo.sublist(i, i + batch > todo.length ? todo.length : i + batch);
      await Future.wait(part.map((item) async {
        final (path, modified) = item;
        MusicInfo info;
        try {
          final meta = await readMetadata(path);
          info = meta == null
              ? localFallbackMusicInfo(path)
              // 没有歌名标签时用文件名
              : localMusicInfo(path, {...meta, if ('${meta['name'] ?? ''}'.trim().isEmpty) 'name': localFallbackMusicInfo(path)['name']});
        } catch (error) {
          info = localFallbackMusicInfo(path);
        }
        _cache[path] = (modified, info);
      }));
      pendingMetadata = todo.length - i - part.length;
      notifyListeners();
    }
  }
}
