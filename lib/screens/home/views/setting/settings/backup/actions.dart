import '../../../../../../config/constant.dart';
import '../../../../../../config/legacy_values.dart';
import '../../../../../../utils/legacy_string.dart';
import '../../../../../../utils/legacy_undefined.dart';
import '../../../../../../utils/legacy_json.dart';
import '../../../../../../core/list.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../models/types.dart';
import '../../../../../../store/list/state.dart';
import '../../../../../../utils/backup.dart';
import '../../../../../../utils/log.dart';
import '../../../../../../utils/tools.dart';

Future<List<Map<String, dynamic>>> _getAllLists() async {
  final lists = <Map<String, dynamic>>[];
  final defaultMusics = await getListMusics(listState.defaultList['id'] as String);
  lists.add({...listState.defaultList, 'list': defaultMusics});
  final loveMusics = await getListMusics(listState.loveList['id'] as String);
  lists.add({...listState.loveList, 'list': loveMusics});
  for (final list in listState.userList) {
    final musics = await getListMusics(list['id']);
    lists.add({...list, 'list': musics});
  }
  return lists;
}

Future<void> _importListData(dynamic lists, List<MusicInfo> Function(dynamic list) convert) async {
  final allLists = await _getAllLists();
  final entries = lists is String ? lists.runes.map(String.fromCharCode) : lists as Iterable;
  for (final raw in entries) {
    try {
      final list = raw;
      dynamic read(String key) => legacyProperty(list, key);
      final idx = allLists.indexWhere((l) => legacyJsonEqual(legacyProperty(l, 'id'), read('id')));
      if (idx > -1) {
        allLists[idx]['list'] = convert(read('list'));
      } else {
        allLists.add({
          'name': read('name'),
          'id': read('id'),
          'list': convert(read('list')),
          'source': read('source'),
          'sourceListId': read('sourceListId'),
          'locationUpdateTime': legacyNullish(read('locationUpdateTime')) ? null : read('locationUpdateTime'),
        });
      }
    } catch (err) {
      // ignore: avoid_print
      print(err);
    }
  }
  final defaultList = allLists.removeAt(0)['list'];
  final loveList = allLists.removeAt(0)['list'];
  await overwriteListFull({'defaultList': defaultList, 'loveList': loveList, 'userList': allLists});
}

List<MusicInfo> _convertOld(dynamic list) => convertLegacyBackupSongs(list);
List<MusicInfo> _convertNew(dynamic list) => convertBackupSongs(list);

Future<void> _importOldListData(dynamic lists) => _importListData(lists, _convertOld);
Future<void> _importNewListData(dynamic lists) => _importListData(lists, _convertNew);

/// 导入单个列表
Future<void> handleImportListPart(Map<String, dynamic> listData, [int? position]) async {
  position ??= listState.userList.length;
  final targetList = listState.allList.where((l) => l['id'] == listData['id']).firstOrNull;
  if (targetList != null) {
    final confirm = await confirmDialog(
      message: i18n.t('list_import_part_confirm', {'importName': legacyProperty(listData, 'name'), 'localName': legacyProperty(targetList, 'name')}),
      cancelButtonText: i18n.t('list_import_part_button_cancel'),
      confirmButtonText: i18n.t('list_import_part_button_confirm'),
      bgClose: false,
      destructive: true,
    );
    if (confirm) {
      listData['name'] = targetList['name'];
      overwriteList(listData).then((_) {
        toast(i18n.t('setting_backup_part_import_list_tip_success'));
      }).catchError((Object err) {
        log.error(err.toString());
        _importFailed();
      });
      return;
    }
    listData['id'] = '${legacyString(legacyProperty(listData, 'id'))}__${DateTime.now().millisecondsSinceEpoch}';
  }
  createList(
    name: legacyProperty(listData, 'name'),
    id: legacyProperty(listData, 'id'),
    list: legacyProperty(listData, 'list'),
    source: legacyProperty(listData, 'source'),
    sourceListId: legacyProperty(listData, 'sourceListId'),
    position: position < -1 ? -1 : position,
  ).then((_) {
    toast(i18n.t('setting_backup_part_import_list_tip_success'));
  }).catchError((Object err) {
    log.error(err.toString());
    _importFailed();
  });
}

/// 导入失败：iOS 没有 toast，用警告框说明没导入成功、该检查什么（原始错误已写日志）。
void _importFailed() {
  showFailureAlert(i18n.t('setting_backup_part_import_list_tip_error'), message: i18n.t('setting_backup_part_import_list_tip_error_reason'));
}

Future<bool> _showConfirm() => confirmDialog(
      message: i18n.t('list_import_part_confirm_tip'),
      cancelButtonText: i18n.t('cancel'),
      confirmButtonText: i18n.t('list_import_part_button_confirm'),
      bgClose: false,
      destructive: true,
    );

/// 返回 true 表示跳过成功提示
Future<bool> _importPlayList(String path) async {
  dynamic configData;
  try {
    configData = await handleReadFile(path);
  } catch (error) {
    log.error(error.toString());
    rethrow;
  }
  return importListBackupData(configData);
}

/// 导入已解析的列表备份数据（本地文件与网盘备份共用）。返回 true 表示跳过成功提示。
Future<bool> importListBackupData(dynamic configData) async {
  switch (configData['type']) {
    case 'defautlList':
      if (!await _showConfirm()) return true;
      await overwriteListMusics(ListIds.defaultList, _convertOld(configData['data']['list']));
      break;
    case 'playList':
      if (!await _showConfirm()) return true;
      await _importOldListData(configData['data']);
      break;
    case 'playList_v2':
      if (!await _showConfirm()) return true;
      await _importNewListData(configData['data']);
      break;
    case 'allData':
      if (!await _showConfirm()) return true;
      if (legacyTruthy(legacyProperty(configData, 'defaultList'))) {
        await overwriteListMusics(ListIds.defaultList, _convertOld(configData['defaultList']['list']));
      } else {
        await _importOldListData(configData['playList']);
      }
      break;
    case 'allData_v2':
      if (!await _showConfirm()) return true;
      await _importNewListData(configData['playList']);
      break;
    case 'playListPart':
      final data = configData['data'] as Map<String, dynamic>;
      data['list'] = _convertOld(data['list']);
      handleImportListPart(data);
      return true;
    case 'playListPart_v2':
      final data = configData['data'] as Map<String, dynamic>;
      data['list'] = _convertNew(data['list']);
      handleImportListPart(data);
      return true;
    default:
      showImportTip(legacyProperty(configData, 'type'));
      break;
  }
  return false;
}

void handleImportList(String path) {
  toast(i18n.t('setting_backup_part_import_list_tip_unzip'));
  _importPlayList(path).then((skipTip) {
    if (skipTip) return;
    toast(i18n.t('setting_backup_part_import_list_tip_success'));
  }).catchError((Object err) {
    log.error(err.toString());
    _importFailed();
  });
}

/// 全部列表的备份数据（本地导出与网盘备份共用）。
Future<dynamic> buildListBackupData() async =>
    legacyJsonDecode(legacyJsonEncode({'type': 'playList_v2', 'data': await _getAllLists()}));

Future<void> _exportAllList(String path) async {
  final data = await buildListBackupData();
  try {
    await handleSaveFile('$path/muselo_list.muselomc', data);
  } catch (error) {
    log.error(error.toString());
  }
}

void handleExportList(String path) {
  toast(i18n.t('setting_backup_part_export_list_tip_zip'));
  _exportAllList(path).then((_) {
    toast(i18n.t('setting_backup_part_export_list_tip_success'));
  }).catchError((Object err) {
    // 原始错误只写日志；警告框说明没导出成功、该检查什么
    log.error(err.toString());
    showFailureAlert(i18n.t('setting_backup_part_export_list_tip_failed'), message: i18n.t('setting_backup_part_export_list_tip_failed_reason'));
  });
}
