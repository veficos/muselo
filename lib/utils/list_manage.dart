import '../config/constant.dart';
import '../models/types.dart';
import 'data.dart' as data;
import 'legacy_undefined.dart';
import 'legacy_type_error.dart';
import 'legacy_map.dart';
import '../config/legacy_values.dart' show legacyTruthy;
import 'legacy_string.dart' show legacyJsonEqual;

// 「我的列表」的内存模型：列表信息与各列表歌曲的缓存。这里只改内存，持久化由调用方负责；
// 修改歌曲的接口返回发生变化的列表 id，供调用方保存和广播。

/// 用户自建列表的信息（不含默认列表和收藏）。
final List<Map<String, dynamic>> userLists = [];

/// 已加载的列表歌曲：列表 id → 歌曲（JS Map 语义的 key 比较）。
final Map<dynamic, List<MusicInfo>> allMusicList = legacyMap<List<MusicInfo>>();

/// 用 [lists] 的副本替换用户列表。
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

/// 从存储加载用户列表信息并替换内存中的列表。
Future<List<Map<String, dynamic>>> getUserLists() async {
  final lists = await data.getUserLists();
  return setUserLists(lists);
}

/// 用完整列表数据整体覆盖（如同步或导入），返回内容有变化的列表 id。
/// [listData] 结构：{defaultList, loveList, userList: [{...info, list}], tempList?}；
/// tempList 只在稍后播放列表已加载时覆盖。不再存在的列表的滚动位置与更新信息会被清理。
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

/// 新建用户列表；id 已存在时忽略。info['position'] 缺省或越界时追加到末尾。
void userListCreate(Map<String, dynamic> info) {
  final id = info['id'];
  if (userLists.any((item) => legacyJsonEqual(legacyProperty(item, 'id'), id))) return;
  _createUserList(info, (info['position'] as num?)?.toInt() ?? -1);
}

/// 删除用户列表及其歌曲缓存、滚动位置与更新信息；返回已加载过歌曲的被删列表 id。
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

/// 更新列表的名称、来源等信息；默认列表与收藏不可修改。
void userListsUpdate(List<Map<String, dynamic>> listInfos) {
  for (final info in listInfos) {
    _updateList(info);
  }
}

/// 把 [ids] 对应的列表移动到 [position]，并刷新它们的 locationUpdateTime。
/// id 不存在时按原版抛出 [LegacyTypeError]。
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

/// 同步读取已加载的列表歌曲；未加载时返回空列表。
List<MusicInfo> getListMusicSync(dynamic id) => legacyTruthy(id) ? allMusicList[id] ?? [] : [];

/// 列表内的歌曲；未加载时从存储读取并缓存。返回的是缓存中的同一个 List。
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

/// 向列表添加歌曲，跳过已存在的 id；[addMusicLocationType] 为 'top' 时插到开头，否则追加到末尾。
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

/// 把歌曲从 [fromId] 移到 [toId]。
Future<List<dynamic>> listMusicMove(dynamic fromId, dynamic toId, List<MusicInfo> musicInfos, dynamic addMusicLocationType) async {
  return [
    ...await listMusicRemove(fromId, musicInfos.map((m) => legacyProperty(m, 'id')).toList()),
    ...await listMusicAdd(toId, musicInfos, addMusicLocationType),
  ];
}

/// 更新列表中歌曲的名称、歌手、来源、时长与 meta；[musicInfos] 每项为 {id: 列表 id, musicInfo}。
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

/// 把 [ids] 对应的歌曲移动到 [position]（支持负数，表示从末尾倒数）；不存在的 id 忽略。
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

/// 清空列表歌曲，返回原本非空的列表 id。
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
