import '../config/constant.dart';
import '../models/types.dart';
import 'data.dart' as data;
import 'legacy_undefined.dart';
import 'legacy_type_error.dart';
import 'legacy_map.dart';
import '../config/legacy_values.dart' show legacyTruthy;
import 'legacy_string.dart' show legacyJsonEqual;

final List<Map<String, dynamic>> userLists = [];
final Map<dynamic, List<MusicInfo>> allMusicList = legacyMap<List<MusicInfo>>();

List<Map<String, dynamic>> setUserLists(List<Map<String, dynamic>> lists) {
  final copy = [...lists];
  userLists
    ..clear()
    ..addAll(copy);
  return userLists;
}

List<MusicInfo> setMusicList(dynamic listId, List<MusicInfo> musicList) {
  allMusicList[listId] = musicList;
  return musicList;
}

void removeMusicList(dynamic id) => allMusicList.remove(id);

Map<String, dynamic> _pickListInfo(Map<String, dynamic> info) => {
      for (final key in ['name', 'id', 'source', 'sourceListId', 'locationUpdateTime'])
        key: legacyProperty(info, key),
    };

void _createUserList(Map<String, dynamic> info, int position) {
  final item = _pickListInfo(info);
  if (position < 0 || position >= userLists.length) {
    userLists.add(item);
  } else {
    userLists.insert(position, item);
  }
}

void _updateList(Map<String, dynamic> info) {
  final id = info['id'];
  switch (id) {
    case ListIds.defaultList:
    case ListIds.love:
      break;
    default:
      final index = userLists.indexWhere((l) => l['id'] == id);
      if (index < 0) return;
      userLists[index] = {
        ...userLists[index],
        for (final key in ['name', 'source', 'sourceListId', 'locationUpdateTime'])
          key: legacyProperty(info, key),
      };
  }
}

void _removeUserList(dynamic id) {
  final index = userLists.indexWhere((l) => legacyJsonEqual(legacyProperty(l, 'id'), id));
  if (index < 0) return;
  userLists.removeAt(index);
}

void _overwriteUserList(List<Map<String, dynamic>> lists) {
  userLists
    ..clear()
    ..addAll(lists);
}

/// 获取用户列表
Future<List<Map<String, dynamic>>> getUserLists() async {
  final lists = await data.getUserLists();
  return setUserLists(lists);
}

/// listData: {defaultList, loveList, userList: [{...info, list}], tempList?}
List<dynamic> listDataOverwrite(Map<String, dynamic> listData) {
  final defaultList = asMapList(listData['defaultList']);
  final loveList = asMapList(listData['loveList']);
  final userList = asMapList(listData['userList']);
  final tempList = listData['tempList'] == null ? null : asMapList(listData['tempList']);

  final updatedListIds = <dynamic>[];
  final newUserIds = <dynamic>[];
  final newUserListInfos = userList.map((l) {
    final listInfo = {...l}..remove('list');
    final id = listInfo['id'];
    if (allMusicList.containsKey(id)) updatedListIds.add(id);
    newUserIds.add(id);
    setMusicList(id, asMapList(l['list']));
    return listInfo;
  }).toList();
  for (final list in userLists) {
    final id = list['id'];
    if (!allMusicList.containsKey(id) ||
        newUserIds.any((newId) => legacySameValueZero(newId, id))) continue;
    removeMusicList(id);
    updatedListIds.add(id);
  }
  _overwriteUserList(newUserListInfos);

  if (allMusicList.containsKey(ListIds.defaultList)) updatedListIds.add(ListIds.defaultList);
  setMusicList(ListIds.defaultList, defaultList);
  setMusicList(ListIds.love, loveList);
  updatedListIds.add(ListIds.love);

  if (tempList != null && allMusicList.containsKey(ListIds.temp)) {
    setMusicList(ListIds.temp, tempList);
    updatedListIds.add(ListIds.temp);
  }
  final newIds = [ListIds.defaultList, ListIds.love, ...userList.map((l) => l['id'])];
  if (tempList != null) newIds.add(ListIds.temp);
  data.overwriteListPosition(newIds);
  data.overwriteListUpdateInfo(newIds);
  return updatedListIds;
}

void userListCreate(Map<String, dynamic> info) {
  final id = info['id'];
  if (userLists.any((item) => legacyJsonEqual(legacyProperty(item, 'id'), id))) return;
  _createUserList(info, (info['position'] as num?)?.toInt() ?? -1);
}

List<dynamic> userListsRemove(List<dynamic> ids) {
  final changedIds = <dynamic>[];
  for (final id in ids) {
    _removeUserList(id);
    if (!allMusicList.containsKey(id)) continue;
    removeMusicList(id);
    data.removeListPosition(id);
    data.removeListUpdateInfo(id);
    changedIds.add(id);
  }
  return changedIds;
}

void userListsUpdate(List<Map<String, dynamic>> listInfos) {
  for (final info in listInfos) {
    _updateList(info);
  }
}

void userListsUpdatePosition(int position, List<String> ids) {
  final newUserLists = [...userLists];
  final updateLists = <Map<String, dynamic>>[];
  final map = <String, Map<String, dynamic>>{};
  for (final item in newUserLists) {
    map[item['id'].toString()] = item;
  }
  for (final id in ids) {
    final listInfo = map[id];
    if (listInfo == null) {
      throw LegacyTypeError("Cannot set properties of undefined (setting 'locationUpdateTime')");
    }
    listInfo['locationUpdateTime'] = DateTime.now().millisecondsSinceEpoch;
    updateLists.add(listInfo);
    map.remove(id);
  }
  final filtered = newUserLists.where((m) => map.containsKey(m['id'].toString())).toList();
  filtered.insertAll(position < filtered.length ? position : filtered.length, updateLists);
  setUserLists(filtered);
}

List<MusicInfo> getListMusicSync(dynamic id) => legacyTruthy(id) ? allMusicList[id] ?? [] : [];

/// 获取列表内的歌曲
Future<List<MusicInfo>> getListMusics(dynamic listId) async {
  if (!legacyTruthy(listId)) return [];
  if (allMusicList.containsKey(listId)) return allMusicList[listId]!;
  final list = await data.getListMusics(listId);
  return setMusicList(listId, list);
}

Future<List<dynamic>> listMusicOverwrite(dynamic listId, List<MusicInfo> musicInfos) async {
  setMusicList(listId, musicInfos);
  return [listId];
}

Future<List<dynamic>> listMusicAdd(dynamic id, List<MusicInfo> musicInfos, dynamic addMusicLocationType) async {
  final targetList = await getListMusics(id);
  final listSet = legacySet();
  for (final item in targetList) {
    listSet.add(legacyProperty(item, 'id'));
  }
  musicInfos = musicInfos.where((item) {
    if (listSet.contains(legacyProperty(item, 'id'))) return false;
    listSet.add(legacyProperty(item, 'id'));
    return true;
  }).toList();
  switch (addMusicLocationType) {
    case 'top':
      targetList.insertAll(0, musicInfos);
      break;
    case 'bottom':
    default:
      targetList.addAll(musicInfos);
      break;
  }
  setMusicList(id, targetList);
  return [id];
}

Future<List<dynamic>> listMusicRemove(dynamic listId, List<dynamic> ids) async {
  final targetList = await getListMusics(listId);
  final idSet = legacySet()..addAll(ids);
  targetList.removeWhere((m) => idSet.contains(legacyProperty(m, 'id')));
  return [listId];
}

Future<List<dynamic>> listMusicMove(dynamic fromId, dynamic toId, List<MusicInfo> musicInfos, dynamic addMusicLocationType) async {
  return [
    ...await listMusicRemove(fromId, musicInfos.map((m) => legacyProperty(m, 'id')).toList()),
    ...await listMusicAdd(toId, musicInfos, addMusicLocationType),
  ];
}

/// musicInfos: [{id: listId, musicInfo}]
Future<List<dynamic>> listMusicUpdateInfo(List<Map<String, dynamic>> musicInfos) async {
  final updateListIds = legacySet();
  for (final item in musicInfos) {
    final id = legacyProperty(item, 'id');
    final musicInfo = asMap(item['musicInfo']);
    final targetList = await getListMusics(id);
    if (targetList.isEmpty) continue;
    final index = targetList.indexWhere((l) => legacyJsonEqual(
      legacyProperty(l, 'id'), legacyProperty(musicInfo, 'id'),
    ));
    if (index < 0) continue;
    final info = legacySongCopy(targetList[index], {
      for (final key in ['name', 'singer', 'source', 'interval', 'meta'])
        key: legacyProperty(musicInfo, key),
    });
    targetList[index] = info;
    updateListIds.add(id);
  }
  return updateListIds.toList();
}

Future<List<dynamic>> listMusicUpdatePosition(dynamic listId, num position, List<dynamic> ids) async {
  final targetList = await getListMusics(listId);
  final infos = <MusicInfo>[];
  final map = legacyMap<MusicInfo>();
  for (final item in targetList) {
    map[legacyProperty(item, 'id')] = item;
  }
  for (final id in ids) {
    final m = map[id];
    if (m == null) continue;
    infos.add(m);
    map.remove(id);
  }
  final list = targetList.where((m) => map.containsKey(legacyProperty(m, 'id'))).toList();
  final rawPosition = position < list.length ? position.toInt() : list.length;
  final insertion = rawPosition < 0
      ? (list.length + rawPosition).clamp(0, list.length)
      : rawPosition.clamp(0, list.length);
  list.insertAll(insertion, infos);
  targetList
    ..clear()
    ..addAll(list);
  return [listId];
}

Future<List<String>> listMusicClear(List<String> ids) async {
  final changedIds = <String>[];
  for (final id in ids) {
    final list = await getListMusics(id);
    if (list.isEmpty) continue;
    setMusicList(id, []);
    changedIds.add(id);
  }
  return changedIds;
}
