import '../../../../../utils/native_modules/background_timer.dart';
import 'dart:async';

import '../../../../../core/list.dart';
import '../../../../../core/list_cover.dart';
import '../../../../../core/local_folder_lists.dart' show handleScanLocalFolders, localMusicInfo;
import '../../../../../core/sync_source_list.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../models/types.dart';
import '../../../../../store/setting/state.dart';
import '../../../../../utils/fs.dart';
import '../../../../../utils/backup.dart';
import '../../../../../utils/index.dart';
import '../../../../../utils/local_media_metadata.dart';
import '../../../../../utils/legacy_error.dart';
import '../../../../../utils/log.dart';
import '../../../../../utils/tools.dart';
import '../../setting/settings/backup/actions.dart' show handleImportListPart;

/// 确认后删除用户列表 [listInfo]。
void handleRemove(Map<String, dynamic> listInfo) {
  confirmDialog(message: i18n.t('list_remove_tip', {'name': listInfo['name']}), confirmButtonText: i18n.t('list_delete'), destructive: true).then((isRemove) {
    if (!isRemove) return;
    removeUserList([listInfo['id']]);
  });
}

// 读取列表导出文件：支持 playListPart（旧版，需转换歌曲格式）与 playListPart_v2；其他类型提示并返回 null。
Future<Map<String, dynamic>?> _readListData(String path) async {
  dynamic configData;
  try {
    configData = await handleReadFile(path);
  } catch (error) {
    log.error(error.toString());
    rethrow;
  }
  Map<String, dynamic> listData;
  switch (configData['type']) {
    case 'playListPart':
      listData = asMap(configData['data']);
      listData['list'] = convertLegacyBackupSongs(listData['list']);
      break;
    case 'playListPart_v2':
      listData = asMap(configData['data']);
      break;
    default:
      showImportTip('${configData['type']}');
      return null;
  }
  return listData;
}

/// 从文件 [path] 导入单个列表，插入到列表位置 [position]。
void handleImport(String path, int position) {
  toast(i18n.t('setting_backup_part_import_list_tip_unzip'));
  _readListData(path).then((listData) {
    if (listData == null) return;
    handleImportListPart(listData, position);
  }).catchError((Object err) {
    // 原始错误只写日志；警告框说明导入失败以及应检查什么
    log.error(err.toString());
    showFailureAlert(i18n.t('setting_backup_part_import_list_tip_error'), message: i18n.t('setting_backup_part_import_list_tip_error_reason'));
  });
}

Future<void> _exportList(Map<String, dynamic> listInfo, String path) async {
  final data = jsonClone({
    'type': 'playListPart_v2',
    'data': {...listInfo, 'list': await getListMusics(listInfo['id'])},
  });
  try {
    await handleSaveFile(joinPath(path, 'muselo_list_part_${filterFileName(listInfo['name'] as String)}.muselomc'), data);
  } catch (error) {
    log.error(error.toString());
  }
}

/// 把列表导出为 `.muselomc` 文件到目录 [path]。
void handleExport(Map<String, dynamic> listInfo, String path) {
  toast(i18n.t('setting_backup_part_export_list_tip_zip'));
  _exportList(listInfo, path).then((_) {
    toast(i18n.t('setting_backup_part_export_list_tip_success'));
  }).catchError((Object err) {
    log.error(err.toString());
    showFailureAlert(i18n.t('setting_backup_part_export_list_tip_failed'), message: i18n.t('setting_backup_part_export_list_tip_failed_reason'));
  });
}

/// 确认后从来源平台重新同步列表 [listInfo] 的歌曲。
void handleSync(Map<String, dynamic> listInfo) {
  confirmDialog(message: i18n.t('list_sync_confirm_tip', {'name': listInfo['name']}), confirmButtonText: i18n.t('list_sync')).then((isSync) {
    if (isSync) _syncList(listInfo);
  });
}

/// 执行同步：失败时用警告框说明并可直接重试（已确认过，重试不再询问）；原始错误写日志。
void _syncList(Map<String, dynamic> listInfo) {
  syncSourceList(listInfo).then((_) {
    toast(i18n.t('list_update_success', {'name': listInfo['name']}));
  }).catchError((Object err) {
    log.error('sync list (${listInfo['id']}) failed: $err');
    showFailureAlert(i18n.t('list_update_error', {'name': listInfo['name']}), message: i18n.t('failure_check_network'), onRetry: () => _syncList(listInfo));
  });
}

/// 选择一张图片作为列表封面；临时文件在设置后删除，失败时弹警告框。
Future<void> handleChangeListCover(Map<String, dynamic> listInfo) async {
  try {
    final picked = await selectDocument(extTypes: ['jpg', 'jpeg', 'png', 'webp', 'gif', 'heic'], toPath: '$temporaryDirectoryPath/list_cover_pick');
    final path = picked?['data'];
    if (path is! String || path.isEmpty) return;
    await setListCover(listInfo['id'], path);
    await unlink(path);
  } catch (error) {
    log.error('Set list cover failed: $error');
    await showFailureAlert(i18n.t('list_cover_change_failed'), message: i18n.t('list_cover_change_failed_tip'));
  }
}

/// 恢复列表默认封面。
void handleResetListCover(Map<String, dynamic> listInfo) {
  clearListCover(listInfo['id']);
}

/// iOS：确认后扫描「文件」App 中本应用的文件夹，按文件夹名创建并同步列表。
void handleScanLocalFolderLists() {
  confirmDialog(message: i18n.t('list_local_folder_scan_tip'), confirmButtonText: i18n.t('list_local_folder_scan_confirm')).then((confirmed) {
    if (confirmed) handleScanLocalFolders();
  });
}

/// 仅凭文件名生成临时的本地歌曲信息（歌名为去掉扩展名的文件名），待读到标签后再更新。
MusicInfo buildLocalMusicInfoByFilePath(FileType file) {
  if (file.name == null) {
    throw const LegacyError("Cannot read property 'lastIndexOf' of null", name: 'TypeError');
  }
  final index = file.name.lastIndexOf('.');
  return {
    'id': file.path,
    'name': file.name.substring(0, index < 0 ? 0 : index),
    'singer': '',
    'source': 'local',
    'interval': null,
    'meta': {'albumName': '', 'filePath': file.path, 'songId': file.path, 'picUrl': '', 'ext': file.name.substring(index + 1)},
  };
}

MusicInfo buildLocalMusicInfo(String filePath, MusicMetadataFull metadata) => localMusicInfo(filePath, metadata);

// 读取标签，每次并发 5 个；读不到元数据的路径记入 [errorPath]。
Future<List<MusicInfo>> _createLocalMusicInfos(List<String> filePaths, List<String> errorPath) async {
  final list = <MusicInfo>[];
  final paths = [...filePaths];
  while (paths.isNotEmpty) {
    final tasks = paths.take(5).toList();
    paths.removeRange(0, tasks.length);
    final res = await Future.wait(
      tasks.where((path) => path.isNotEmpty).map((path) async => (path, await readMetadata(path))),
      eagerError: true,
    );
    for (final (path, info) in res) {
      if (info == null) {
        errorPath.add(path);
        continue;
      }
      list.add(buildLocalMusicInfo(path, info));
    }
  }
  return list;
}

// 合并 1 秒内的批量更新：解析成功的歌曲更新进列表，解析失败的路径从列表移除。
void Function(List<MusicInfo> musicInfos, [List<String>? errorPath]) _createThrottleAddMusics(
    Future<void> Function(dynamic listId, List<MusicInfo> musicInfos) add, Future<void> Function(dynamic listId, List<String> errorPath) remove, dynamic listId) {
  Timer? timer;
  var pendingInfos = <MusicInfo>[];
  var pendingErrors = <String>[];
  return (musicInfos, [errorPath]) {
    if (musicInfos.isNotEmpty) pendingInfos = [...pendingInfos, ...musicInfos];
    if (errorPath != null) pendingErrors = [...pendingErrors, ...errorPath];
    if (timer != null) return;
    timer = backgroundTimeout(const Duration(seconds: 1), () async {
      timer = null;
      final infos = pendingInfos;
      pendingInfos = [];
      final errors = pendingErrors;
      pendingErrors = [];
      if (infos.isNotEmpty) await add(listId, infos);
      if (errors.isNotEmpty) await remove(listId, errors);
    });
  };
}

// 每 10 个文件一批读取标签并交给节流更新，结束后提示成功/失败数量，最后一次调用冲刷剩余队列并移除失败项。
Future<void> _handleUpdateMusics(List<String> filePaths, void Function(List<MusicInfo>, [List<String>?]) throttleUpdateMusics) async {
  final total = filePaths.length;
  final errorPath = <String>[];
  for (var index = 0; index < filePaths.length; index += 10) {
    final paths = filePaths.sublist(index, index + 10 > filePaths.length ? filePaths.length : index + 10);
    final musicInfos = await _createLocalMusicInfos(paths, errorPath);
    if (musicInfos.isNotEmpty) throttleUpdateMusics(musicInfos);
  }
  if (errorPath.isNotEmpty) {
    log.warn('Parse metadata failed:\n${errorPath.map((p) => p.split('/').last).join('\n')}');
    toast(i18n.t('list_select_local_file_result_failed_tip', {'total': total, 'success': total - errorPath.length, 'failed': errorPath.length}), 'long');
  } else {
    toast(i18n.t('list_select_local_file_result_tip', {'total': total}), 'long');
  }
  throttleUpdateMusics([], errorPath);
}

/// 扫描目录 [path] 下的音频文件并导入到列表。
Future<void> handleImportMediaFile(Map<String, dynamic> listInfo, String path) async {
  setFetchingListStatus(listInfo['id'], true);
  await _importLocalFiles(listInfo, await scanAudioFiles(path));
  setFetchingListStatus(listInfo['id'], false);
}

/// 把指定的歌曲文件加入列表（iOS 从「文件」导入、PC 拖入文件时使用）：先按文件名加入，再分批读取标签更新。
///
/// [onAdded] 在歌曲按文件名加入列表后、读取标签前调用（拖入后立即播放并定位用）。导入期间列表显示加载状态。
Future<void> handleImportLocalPaths(Map<String, dynamic> listInfo, List<String> paths, {FutureOr<void> Function()? onAdded}) async {
  setFetchingListStatus(listInfo['id'], true);
  await _importLocalFiles(listInfo, [
    for (final path in paths)
      FileType(name: path.substring(path.lastIndexOf(RegExp(r'[/\\]')) + 1), path: path, isDirectory: false, isFile: true, size: 0, lastModified: 0),
  ], onAdded: onAdded);
  setFetchingListStatus(listInfo['id'], false);
}

Future<void> _importLocalFiles(Map<String, dynamic> listInfo, List<FileType> files, {FutureOr<void> Function()? onAdded}) async {
  if (files.isNotEmpty) {
    final throttleUpdateMusics = _createThrottleAddMusics(
      (listId, musicInfos) => updateListMusics(musicInfos.map((info) => <String, dynamic>{'id': listId, 'musicInfo': info}).toList()),
      (listId, errorPath) => removeListMusics(listId, errorPath),
      listInfo['id'],
    );
    await addListMusics(listInfo['id'], files.map(buildLocalMusicInfoByFilePath).toList(), settingState.setting['list.addMusicLocationType']);
    toast(i18n.t('list_select_local_file_temp_add_tip', {'total': files.length}), 'long');
    await onAdded?.call();
    await _handleUpdateMusics(files.map((f) => f.path).toList(), throttleUpdateMusics);
  } else {
    // 选的文件夹里没有歌曲：这是对用户操作的结果说明，用警告框（iOS 没有 toast）
    await showFailureAlert(i18n.t('list_select_local_file_empty_tip'));
  }
}
