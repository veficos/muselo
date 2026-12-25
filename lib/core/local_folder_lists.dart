import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleListener;

import '../lang/i18n.dart';
import '../models/types.dart';
import '../plugins/storage.dart';
import '../store/list/state.dart';
import '../store/setting/state.dart';
import '../utils/common.dart' show formatPlayTime2;
import '../utils/fs.dart';
import '../utils/local_media_metadata.dart';
import '../utils/log.dart';
import '../utils/tools.dart' show toast;
import 'ios_document_import.dart' show iosImportDirName;
import 'list.dart';

// 本地文件夹歌单（目前仅 iOS）：扫描「文件」App 中本应用的文档目录，每个含歌曲的文件夹对应一个歌单，
// 并在启动和回到前台时自动同步增删。

/// 本地文件夹生成的歌单的 source 值；其 sourceListId 为相对扫描根目录的文件夹路径（根目录为空串）。
const localFolderListSource = 'local_folder';

/// 存储自动同步开关与已知文件夹。
const _storageKey = '@local_folder_lists';

/// 扫描根目录下不参与扫描的文件夹：应用自身的目录（主题图片、播放缓存等）和系统收件箱 Inbox。
const localScanSkipDirs = {'theme_images', 'TrackPlayer', 'TrackPlayerCache', 'Inbox'};
/// 最大递归深度。
const _maxDepth = 8;

/// 一个直接包含音频文件的文件夹。
class LocalFolder {
  /// 相对扫描根目录的路径，空串表示根目录。
  final String relPath;

  /// 文件夹内（不含子文件夹）的音频文件绝对路径，按路径不区分大小写排序。
  final List<String> files;
  const LocalFolder(this.relPath, this.files);
}

/// 是否为可识别的音频文件（跳过隐藏文件）。
bool isLocalAudioFile(String name) {
  if (name.startsWith('.')) return false;
  if (audioMimeType(name) != null) return true;
  return extname(name).toLowerCase() == 'ogg';
}

/// 递归扫描 [root]（不跟随符号链接、跳过隐藏文件夹），返回直接包含音频文件的文件夹。
///
/// [skipRootDirs] 为根目录下要跳过的文件夹名。无法读取的文件夹记日志后跳过。
Future<List<LocalFolder>> scanLocalFolders(String root, {Set<String> skipRootDirs = localScanSkipDirs}) async {
  final result = <LocalFolder>[];
  Future<void> walk(Directory dir, String rel, int depth) async {
    final files = <String>[];
    final dirs = <(Directory, String)>[];
    try {
      await for (final entry in dir.list(followLinks: false)) {
        final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (entry is Directory) {
          if (name.startsWith('.') || (rel.isEmpty && skipRootDirs.contains(name))) continue;
          dirs.add((entry, rel.isEmpty ? name : '$rel/$name'));
        } else if (entry is File && isLocalAudioFile(name)) {
          files.add(entry.path);
        }
      }
    } on FileSystemException catch (error) {
      log.warn('Scan local folder failed: ${error.message}');
      return;
    }
    if (files.isNotEmpty) {
      files.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      result.add(LocalFolder(rel, files));
    }
    if (depth >= _maxDepth) return;
    dirs.sort((a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase()));
    for (final (child, childRel) in dirs) {
      await walk(child, childRel, depth + 1);
    }
  }

  final dir = Directory(root);
  if (await dir.exists()) await walk(dir, '', 0);
  return result;
}

/// 为文件夹生成歌单名：默认用文件夹名，多个文件夹同名时改用 `a / b` 形式的相对路径区分，根目录用 [rootName]。
Map<String, String> localFolderListNames(Iterable<String> relPaths, String rootName) {
  String base(String rel) => rel.isEmpty ? rootName : rel.split('/').last;
  final counts = <String, int>{};
  for (final rel in relPaths) {
    counts.update(base(rel), (v) => v + 1, ifAbsent: () => 1);
  }
  return {
    for (final rel in relPaths)
      rel: rel.isNotEmpty && counts[base(rel)]! > 1 ? rel.split('/').join(' / ') : base(rel),
  };
}

/// 文件相对扫描根目录的路径；先修正 iOS 容器路径的变化，使旧记录仍能对上。不在根目录下时返回 null。
String? localRelativePath(String path, String root) {
  final current = rebaseIosDocumentsPath(path, root);
  final prefix = root.endsWith('/') ? root : '$root/';
  return current.startsWith(prefix) ? current.substring(prefix.length) : null;
}

String _dirOf(String rel) {
  final idx = rel.lastIndexOf('/');
  return idx < 0 ? '' : rel.substring(0, idx);
}

/// 用文件路径和元数据生成本地歌曲信息，歌曲 id 即文件路径。
MusicInfo localMusicInfo(String filePath, MusicMetadataFull metadata) => {
  'id': filePath,
  'name': metadata['name'],
  'singer': metadata['singer'],
  'source': 'local',
  'interval': formatPlayTime2((metadata['interval'] as num?) ?? 0),
  'meta': {'albumName': metadata['albumName'], 'filePath': filePath, 'songId': filePath, 'picUrl': '', 'ext': metadata['ext']},
};

/// 读不到标签时按文件名生成歌曲信息，歌名为去掉扩展名的文件名。
MusicInfo localFallbackMusicInfo(String filePath) {
  final name = filePath.split('/').last;
  final dot = name.lastIndexOf('.');
  return localMusicInfo(filePath, {
    'name': dot > 0 ? name.substring(0, dot) : name,
    'singer': '',
    'albumName': '',
    'interval': 0,
    'ext': dot > 0 ? name.substring(dot + 1) : '',
  });
}

/// 读取元数据生成歌曲信息，每批 5 个并发；读取失败的退回按文件名生成。
Future<List<MusicInfo>> _readMusicInfos(List<String> paths) async {
  final infos = <MusicInfo>[];
  for (var i = 0; i < paths.length; i += 5) {
    final batch = paths.sublist(i, i + 5 > paths.length ? paths.length : i + 5);
    infos.addAll(await Future.wait(batch.map((path) async {
      try {
        final meta = await readMetadata(path);
        if (meta != null) return localMusicInfo(path, meta);
      } catch (error) {
        log.warn('Read local metadata failed: ${path.split('/').last} $error');
      }
      return localFallbackMusicInfo(path);
    })));
  }
  return infos;
}

/// 一次同步的统计结果。
class LocalFolderSyncResult {
  int folders = 0;
  int createdLists = 0;
  int removedLists = 0;
  int added = 0;
  int removed = 0;
  bool get changed => createdLists > 0 || removedLists > 0 || added > 0 || removed > 0;
}

/// 持久化的同步状态。
class _SyncState {
  bool enabled;

  /// 曾经生成过歌单的文件夹；用户删除对应歌单后，自动同步不会再重新创建。
  final Set<String> known;
  _SyncState(this.enabled, this.known);

  static Future<_SyncState> load() async {
    final raw = await getData<dynamic>(_storageKey);
    if (raw is! Map) return _SyncState(false, {});
    final known = raw['known'];
    return _SyncState(raw['enabled'] == true, {if (known is List) ...known.whereType<String>()});
  }

  Future<void> save() => saveData(_storageKey, {'enabled': enabled, 'known': known.toList()..sort()});
}

/// 本地文件夹同步只在 iOS 提供。
bool get localFolderListsSupported => Platform.isIOS;

Future<LocalFolderSyncResult>? _running;

/// 扫描文件夹并同步歌单：每个含歌曲的文件夹对应一个同名歌单，新增文件加入歌单，已删除的文件从歌单移除。
///
/// [manual] 表示用户主动触发：会开启自动同步，并重新创建用户删除过的歌单；非主动触发且未开启自动同步时
/// 什么也不做。并发调用共享同一次同步。[root] 默认为应用文档目录。
Future<LocalFolderSyncResult> syncLocalFolderLists({required bool manual, String? root}) {
  return _running ??= _sync(manual, root ?? externalStorageDirectoryPath).whenComplete(() => _running = null);
}

Future<LocalFolderSyncResult> _sync(bool manual, String root) async {
  final result = LocalFolderSyncResult();
  final state = await _SyncState.load();
  if (!manual && !state.enabled) return result;
  // 从「文件」App 导入的副本已加进用户选的歌单，不再按文件夹另外生成歌单
  final folders = await scanLocalFolders(root, skipRootDirs: {...localScanSkipDirs, iosImportDirName});
  result.folders = folders.length;
  final names = localFolderListNames(folders.map((f) => f.relPath), i18n.t('list_local_folder_root'));
  final lists = <String, Map<String, dynamic>>{
    for (final l in listState.userList)
      if (l['source'] == localFolderListSource && l['sourceListId'] is String) l['sourceListId'] as String: l,
  };
  final idBase = DateTime.now().millisecondsSinceEpoch;
  var idOffset = 0;
  String newListId() {
    String id;
    do {
      id = 'userlist_${idBase + idOffset++}';
    } while (listState.userList.any((l) => l['id'] == id));
    return id;
  }

  for (final folder in folders) {
    final listInfo = lists.remove(folder.relPath);
    if (listInfo == null) {
      if (!manual && state.known.contains(folder.relPath)) continue;
      final infos = await _readMusicInfos(folder.files);
      await createList(
        name: names[folder.relPath],
        id: newListId(),
        list: infos,
        source: localFolderListSource,
        sourceListId: folder.relPath,
      );
      state.known.add(folder.relPath);
      result.createdLists++;
      result.added += infos.length;
      continue;
    }
    state.known.add(folder.relPath);
    await _syncList(listInfo, folder, root, result);
  }

  // 文件夹已不存在：移除其中的歌曲，歌单因此变空时一并删除
  for (final entry in lists.entries) {
    await _syncList(entry.value, LocalFolder(entry.key, const []), root, result);
    state.known.remove(entry.key);
  }

  // 只记住仍存在的文件夹，这样文件夹被删除后再出现时可以再次自动创建
  final current = {for (final f in folders) f.relPath};
  state.known.removeWhere((rel) => !current.contains(rel));
  if (manual) state.enabled = true;
  await state.save();
  return result;
}

/// 同步单个歌单：移除磁盘上已不存在的本文件夹歌曲，加入新文件；歌单因此全部清空时删除歌单。
Future<void> _syncList(Map<String, dynamic> listInfo, LocalFolder folder, String root, LocalFolderSyncResult result) async {
  final id = listInfo['id'];
  final musics = await getListMusics(id);
  final onDisk = {for (final f in folder.files) localRelativePath(f, root)};
  final existing = <String>{};
  final removeIds = <dynamic>[];
  for (final m in musics) {
    if (m['source'] != 'local') continue;
    final meta = m['meta'];
    final filePath = meta is Map ? meta['filePath'] : null;
    if (filePath is! String) continue;
    final rel = localRelativePath(filePath, root);
    if (rel == null) continue;
    existing.add(rel);
    // 只管理属于该文件夹的歌曲，用户手动加入的其它歌曲保持不变
    if (_dirOf(rel) == folder.relPath && !onDisk.contains(rel)) removeIds.add(m['id']);
  }
  final newFiles = folder.files.where((f) => !existing.contains(localRelativePath(f, root))).toList();
  if (folder.files.isEmpty && removeIds.length == musics.length) {
    await removeUserList([id]);
    result.removedLists++;
    result.removed += removeIds.length;
    return;
  }
  if (newFiles.isEmpty && removeIds.isEmpty) return;
  setFetchingListStatus(id, true);
  try {
    if (removeIds.isNotEmpty) {
      await removeListMusics(id, removeIds);
      result.removed += removeIds.length;
    }
    if (newFiles.isNotEmpty) {
      final infos = await _readMusicInfos(newFiles);
      await addListMusics(id, infos, settingState.setting['list.addMusicLocationType']);
      result.added += infos.length;
    }
  } finally {
    setFetchingListStatus(id, false);
  }
}

/// 同步结果的提示文案。
String localFolderSyncSummary(LocalFolderSyncResult r) => i18n.t('list_local_folder_sync_tip', {
  'lists': r.createdLists,
  'added': r.added,
  'removed': r.removed,
});

/// 用户主动扫描：执行同步并用 toast 提示结果。
Future<void> handleScanLocalFolders() async {
  toast(i18n.t('list_local_folder_scanning'));
  try {
    final r = await syncLocalFolderLists(manual: true);
    if (r.folders == 0) {
      toast(i18n.t('list_local_folder_empty_tip'), 'long');
    } else {
      toast(r.changed ? localFolderSyncSummary(r) : i18n.t('list_local_folder_no_change'), 'long');
    }
  } catch (error) {
    log.error('Scan local folders failed: $error');
    toast(i18n.t('list_local_folder_failed'));
  }
}

AppLifecycleListener? _lifecycle;
DateTime _lastAutoSync = DateTime.fromMillisecondsSinceEpoch(0);

/// 自动同步，15 秒内只执行一次；有变化时提示。
Future<void> _autoSync() async {
  final now = DateTime.now();
  if (now.difference(_lastAutoSync) < const Duration(seconds: 15)) return;
  _lastAutoSync = now;
  try {
    final r = await syncLocalFolderLists(manual: false);
    if (r.changed) toast(localFolderSyncSummary(r), 'long');
  } catch (error) {
    log.warn('Auto sync local folders failed: $error');
  }
}

/// 注册自动同步：启动 2 秒后与每次回到前台时执行（是否真正同步取决于用户是否开启过）。仅 iOS，重复调用无效。
void scheduleLocalFolderAutoSync() {
  if (!localFolderListsSupported || _lifecycle != null) return;
  _lifecycle = AppLifecycleListener(onResume: () => unawaited(_autoSync()));
  Timer(const Duration(seconds: 2), () => unawaited(_autoSync()));
}
