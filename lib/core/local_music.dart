import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../lang/i18n.dart';
import '../models/types.dart';
import '../utils/fs.dart';
import '../utils/local_media_metadata.dart';
import '../utils/log.dart';
import '../utils/platform_features.dart' show isDesktopPlatform;
import 'common.dart' show checkStoragePermissions;
import 'desktop_music_dirs.dart';
import 'local_folder_lists.dart' show LocalFolder, isLocalAudioFile, localFallbackMusicInfo, localMusicInfo, localScanSkipDirs, scanLocalFolders;

// 本机上的全部音乐（设置 › 数据与存储 › 本地音乐）：扫描本机存储与应用内下载目录中的音频文件，
// 按文件夹分组，读取标签得到歌名、歌手、专辑与时长。
//
// - Android：扫描共享存储（需要「所有文件访问」权限，没有时只扫描应用内下载目录），跳过 Android 等系统目录。
// - iOS：扫描「文件」App 中本应用的文件夹，以及应用内下载目录。
// - PC：扫描用户添加的音乐文件夹（默认系统「音乐」文件夹，见 core/desktop_music_dirs.dart）与下载目录，
//   并监视这些文件夹，音频文件增删改时自动重新扫描。
//
// 结果只保存在内存里；标签按 文件路径 + 修改时间 缓存，重新扫描时只读取新增或改动过的文件。

/// 一个直接包含音频文件的文件夹。
class LocalMusicFolder {
  /// 文件夹的绝对路径。
  final String path;

  /// 显示名：根目录名加相对路径（以「 / 」分隔）；根目录本身只用根目录名。
  final String label;

  /// 文件夹内（不含子文件夹）的音频文件绝对路径，按路径排序。
  final List<String> files;
  const LocalMusicFolder(this.path, this.label, this.files);
}

/// 一个扫描根目录：路径、显示名、根目录下要跳过的文件夹名。
class LocalMusicRoot {
  final String path;
  final String label;
  final Set<String> skipDirs;
  const LocalMusicRoot(this.path, this.label, {this.skipDirs = localScanSkipDirs});
}

/// Android 共享存储根目录下不扫描的文件夹：应用私有数据与系统提示音目录。
const androidSkipRootDirs = {...localScanSkipDirs, 'Android', 'Notifications', 'Ringtones', 'Alarms'};

/// 把扫描结果转换成带绝对路径和显示名的 [LocalMusicFolder]。
List<LocalMusicFolder> localMusicFoldersOf(LocalMusicRoot root, List<LocalFolder> folders) => [
  for (final f in folders)
    LocalMusicFolder(
      f.relPath.isEmpty ? root.path : '${root.path}/${f.relPath}',
      f.relPath.isEmpty ? root.label : (root.label.isEmpty ? f.relPath.split('/').join(' / ') : '${root.label} / ${f.relPath.split('/').join(' / ')}'),
      f.files,
    ),
];

/// 按歌名排序（不区分大小写），歌名相同时按歌手。
List<MusicInfo> sortLocalSongs(Iterable<MusicInfo> songs) => songs.toList()
  ..sort((a, b) {
    final r = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return r != 0 ? r : a.singer.toLowerCase().compareTo(b.singer.toLowerCase());
  });

/// 本地音乐库（单例）。扫描状态或结果变化时通知监听者。
class LocalMusicLibrary extends ChangeNotifier {
  LocalMusicLibrary._();
  static final instance = LocalMusicLibrary._();

  /// 是否已扫描过（首次进入页面时自动扫描）。
  bool loaded = false;

  /// 是否正在扫描文件夹。
  bool scanning = false;

  /// 还在等待读取标签的歌曲数。
  int pendingMetadata = 0;

  /// Android 没有「所有文件访问」权限，因此只扫描了应用内下载目录。
  bool storageDenied = false;

  /// 最近一次扫描得到的文件夹。
  List<LocalMusicFolder> folders = const [];

  /// 文件路径 → (修改时间毫秒, 歌曲信息)。
  final Map<String, (int, MusicInfo)> _cache = {};
  Future<void>? _running;
  /// 扫描代数，新扫描开始后旧的标签读取会提前停止。
  int _generation = 0;

  /// 全部歌曲数。
  int get songCount => folders.fold(0, (n, f) => n + f.files.length);

  /// 某个文件的歌曲信息；标签还没读到时按文件名生成。
  MusicInfo infoOf(String path) => _cache[path]?.$2 ?? localFallbackMusicInfo(path);

  /// 全部歌曲（按歌名排序），或 [folder] 中的歌曲（按文件顺序）。
  List<MusicInfo> songs([LocalMusicFolder? folder]) =>
      folder == null ? sortLocalSongs([for (final f in folders) for (final p in f.files) infoOf(p)]) : [for (final p in folder.files) infoOf(p)];

  /// 尚未扫描过时扫描，否则直接返回。
  Future<void> ensureLoaded() => loaded ? Future.value() : scan();

  /// 重新扫描；正在扫描时复用同一次扫描。
  Future<void> scan() => _running ??= _scan().whenComplete(() => _running = null);

  Timer? _downloadRescan;

  /// 手机上一首歌下载完成后调用：已扫描过时 2 秒后重新扫描，让下载的歌出现在「本地音乐」里
  /// （下载页不再列出已下载的歌，统一在本地音乐里查看）。连续完成多首时只扫一次。
  /// PC 有目录监视，不走这里。
  void refreshAfterDownload() {
    if (isDesktopPlatform || !loaded) return;
    _downloadRescan?.cancel();
    _downloadRescan = Timer(const Duration(seconds: 2), () => unawaited(scan()));
  }

  /// 按平台确定要扫描的根目录，并去掉不存在的目录。
  Future<List<LocalMusicRoot>> _roots() async {
    final roots = <LocalMusicRoot>[];
    if (isDesktopPlatform) {
      for (final folder in await desktopMusicFolders()) {
        roots.add(LocalMusicRoot(folder, _baseName(folder)));
      }
      // 下载目录不在任何音乐文件夹里时单独扫描
      final downloads = await desktopDownloadDirectory();
      if (!await insideDesktopMusicFolders(downloads)) {
        roots.add(LocalMusicRoot(downloads, i18n.t('local_music_downloads')));
      }
    } else if (Platform.isAndroid) {
      storageDenied = !await checkStoragePermissions();
      if (!storageDenied) roots.add(LocalMusicRoot(externalStorageDirectoryPath, i18n.t('local_music_storage'), skipDirs: androidSkipRootDirs));
    } else {
      roots.add(LocalMusicRoot(externalStorageDirectoryPath, i18n.t('local_music_files_app')));
    }
    roots.removeWhere((r) => !Directory(r.path).existsSync());
    // 没有存储权限时（以及 iOS 上），网盘与在线歌曲下载到这里
    final appDownloads = '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}cloud_downloads';
    // PC 没有「音乐」文件夹时下载目录默认就是它，不能扫两遍，否则歌曲会重复出现
    if (!roots.any((r) => r.path == appDownloads)) roots.add(LocalMusicRoot(appDownloads, i18n.t('local_music_app_downloads')));
    return roots;
  }

  /// 扫描文件夹并通知界面，然后后台读取标签。
  Future<void> _scan() async {
    final generation = ++_generation;
    scanning = true;
    notifyListeners();
    try {
      final found = <LocalMusicFolder>[];
      final roots = await _roots();
      for (final root in roots) {
        found.addAll(localMusicFoldersOf(root, await scanLocalFolders(root.path, skipRootDirs: root.skipDirs)));
      }
      folders = found;
      loaded = true;
      if (isDesktopPlatform) unawaited(_watch(roots));
    } catch (error) {
      log.warn('[本地音乐] 扫描失败：$error');
      loaded = true;
    } finally {
      scanning = false;
      notifyListeners();
    }
    await _readMetadata(generation);
  }

  static String _baseName(String path) {
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? path : parts.last;
  }

  // ---- PC：监视音乐文件夹，有变化时自动重新扫描 ----

  final List<StreamSubscription<FileSystemEvent>> _watchers = [];
  Timer? _rescanTimer;

  /// 重建文件夹监视。Windows / macOS 支持递归监视根目录；Linux（inotify）不支持递归，
  /// 只能逐个监视根目录与每个含音频的文件夹（新建的深层子目录要等下次扫描后才会被监视）。
  Future<void> _watch(List<LocalMusicRoot> roots) async {
    for (final w in _watchers) {
      await w.cancel();
    }
    _watchers.clear();
    final recursive = !Platform.isLinux;
    final dirs = <String>{
      for (final r in roots) r.path,
      if (!recursive) for (final f in folders) f.path,
    };
    for (final path in dirs) {
      try {
        _watchers.add(Directory(path).watch(recursive: recursive).listen(_onFsEvent, onError: (_) {}));
      } catch (error) {
        log.warn('[本地音乐] 无法监视 $path：$error');
      }
    }
  }

  void _onFsEvent(FileSystemEvent event) {
    final name = event.path.split(RegExp(r'[\\/]')).last;
    // 只关心音频文件与文件夹的变化；下载中的临时文件、歌词、封面等一律忽略
    if (!event.isDirectory && !isLocalAudioFile(name)) return;
    scheduleRescan();
  }

  /// 停止文件夹监视并取消待执行的重新扫描；PC 关闭窗口退出前调用。
  Future<void> stopWatching() async {
    _rescanTimer?.cancel();
    _rescanTimer = null;
    final watchers = List.of(_watchers);
    _watchers.clear();
    for (final w in watchers) {
      await w.cancel();
    }
  }

  /// 延迟 [delay] 后重新扫描，合并短时间内的多次变化（例如复制一整张专辑）。
  void scheduleRescan([Duration delay = const Duration(seconds: 2)]) {
    _rescanTimer?.cancel();
    _rescanTimer = Timer(delay, () => unawaited(scan()));
  }

  /// 读取新增或改动过的文件的标签（每批 8 个并发），每读完一批刷新一次界面；
  /// 同时清掉已不存在的文件的缓存。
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
              // 有标签但歌名为空时改用文件名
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
