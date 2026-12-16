import '../models/types.dart';
import '../plugins/storage.dart';
import '../utils/data.dart';
import '../utils/backup.dart';
import 'legacy_values.dart';
import '../utils/list_manage.dart';
import '../utils/legacy_object_property.dart' show legacySetProperty;
import '../utils/legacy_sort.dart';
import '../utils/legacy_string.dart' show legacyString, legacyJsonNumber;
import '../utils/legacy_undefined.dart';
import 'constant.dart';

Future<Map<String, dynamic>> getAllListData() async {
  const defaultListKey = '${StorageDataPrefixOld.list}default';
  const loveListKey = '${StorageDataPrefixOld.list}love';
  dynamic defaultList = legacyUndefined;
  dynamic loveList = legacyUndefined;
  final userList = <dynamic>[];
  final keys = await getAllKeys();
  final listKeys = keys
      .where((k) => k.startsWith(StorageDataPrefixOld.list))
      .toList();
  final listData = await getDataMultiple(listKeys);
  for (final e in listData) {
    switch (e.key) {
      case defaultListKey:
        defaultList = e.value;
        break;
      case loveListKey:
        loveList = e.value;
        break;
      default:
        userList.add(e.value);
    }
  }
  final listSort = await getData<dynamic>(StorageDataPrefixOld.listSort) ?? {};
  dynamic position(dynamic list) =>
      legacyProperty(listSort, legacyString(legacyProperty(list, 'id')));
  legacyHermesSort<dynamic>(userList, (a, b) {
    final sa = position(a);
    if (legacyNullish(sa)) return legacyNullish(position(b)) ? -1 : 1;
    final sb = position(b);
    if (legacyNullish(sb)) return 1;
    return legacyJsonNumber(sa) - legacyJsonNumber(sb);
  });
  for (var index = 0; index < userList.length; index++) {
    final list = userList[index];
    if (legacyNullish(position(list))) {
      legacySetProperty(
        listSort,
        legacyString(legacyProperty(list, 'id')),
        index,
      );
      if (list is Map) list.remove('location');
    }
  }
  return {
    'defaultList': defaultList,
    'loveList': loveList,
    'userList': userList,
  };
}

/// 迁移旧存储格式（StorageDataPrefixOld，上游 v1.0.0 之前）的列表数据
Future<void> migrateListData() async {
  final playList = await getAllListData();
  final listDataAll = <String, dynamic>{
    'defaultList': <MusicInfo>[],
    'loveList': <MusicInfo>[],
    'userList': <Map<String, dynamic>>[],
    'tempList': <MusicInfo>[],
  };
  List<MusicInfo> convertList(dynamic value) {
    if (value is! Map) {
      throw const FormatException('Invalid legacy list record');
    }
    return convertLegacyBackupSongs(value['list']);
  }

  if (legacyTruthy(playList['defaultList'])) {
    listDataAll['defaultList'] = convertList(playList['defaultList']);
  }
  if (legacyTruthy(playList['loveList'])) {
    listDataAll['loveList'] = convertList(playList['loveList']);
  }
  listDataAll['userList'] = (playList['userList'] as List<dynamic>)
      .map(
        (l) => {
          ...asMap(l),
          'locationUpdateTime':
              legacyNullish(legacyProperty(l, 'locationUpdateTime'))
              ? null
              : legacyProperty(l, 'locationUpdateTime'),
          'list': convertList(l),
        },
      )
      .toList();
  listDataOverwrite(listDataAll);
  await saveUserList(userLists);
  final allListIds = [
    ListIds.defaultList,
    ListIds.love,
    ...userLists.map((l) => l['id']),
  ];
  await saveListMusics(
    allListIds
        .map((id) => (id: id, musics: allMusicList[id] ?? <MusicInfo>[]))
        .toList(),
  );
  await removeData(StorageDataPrefixOld.listSort);

  final listPosition = await getData<dynamic>(
    StorageDataPrefixOld.listPosition,
  );
  if (listPosition != null) {
    await saveData(StorageDataPrefix.listScrollPosition, listPosition);
    await removeData(StorageDataPrefixOld.listPosition);
  }
}

num _timeStr2Intv(String timeStr) {
  final intvArr = timeStr.split(':');
  var intv = 0.0;
  var unit = 1.0;
  while (intvArr.isNotEmpty) {
    intv += legacyParseInt(intvArr.removeLast()) * unit;
    unit *= 60;
  }
  return intv;
}

Future<void> _migratePlayInfo() async {
  final playInfo = await getData<dynamic>(StorageDataPrefixOld.playInfo);
  if (legacyNullish(playInfo)) return;
  if (playInfo is Map) playInfo.remove('list');
  final maxTime = legacyProperty(playInfo, 'maxTime');
  if (legacyTruthy(maxTime)) {
    if (maxTime is! String) {
      throw const FormatException('Invalid legacy play duration');
    }
    final duration = _timeStr2Intv(maxTime);
    legacySetProperty(playInfo, 'maxTime', duration.isFinite ? duration : null);
  }
  await saveData(StorageDataPrefix.playInfo, playInfo);
}

/// 迁移旧存储格式（StorageDataPrefixOld，上游 v1.0.0 之前）的播放信息
Future<void> migrateMetaData() async {
  await _migratePlayInfo();
}
