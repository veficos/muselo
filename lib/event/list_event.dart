import '../config/constant.dart';
import '../config/legacy_values.dart' show legacyNumberString;
import '../core/list.dart' as core_list;
import '../models/types.dart';
import '../store/list/state.dart';
import '../utils/data.dart' as data;
import '../utils/list_manage.dart' as lm;
import '../utils/legacy_object_property.dart' show legacyIterable, legacySetProperty;
import '../utils/legacy_type_error.dart';
import '../utils/legacy_undefined.dart';
import 'app_event.dart';
import 'event.dart';

Future<void> _updateUserList(List<Map<String, dynamic>> userLists) async {
  await data.saveUserList(userLists);
  core_list.setUserList([...userLists]);
}

void _checkListExist(List<dynamic> changedIds) {
  final index = changedIds.indexOf(listState.activeListId);
  if (index < 0 || listState.allList.any((l) => l['id'] == listState.activeListId)) return;
  core_list.setActiveList(ListIds.defaultList);
}

Future<void> checkUpdateList(List<dynamic> changedIds) async {
  if (changedIds.isEmpty) return;
  await data.saveListMusics(changedIds.map((id) => (id: id, musics: lm.allMusicList[id] ?? <MusicInfo>[])).toList());
  appEvent.myListMusicUpdate(changedIds);
}

/// 兼容v2.3.0之前版本插入数字类型的ID导致其意外在末尾追加 .0 的问题，确保所有ID都是字符串类型
void _fixListIdType(dynamic lists) {
  for (final list in legacyIterable(lists)) {
    final sourceListId = legacyProperty(list, 'sourceListId');
    if (sourceListId is num) {
      legacySetProperty(list, 'sourceListId', legacyNumberString(sourceListId));
      final id = legacyProperty(list, 'id');
      if (id is num) legacySetProperty(list, 'id', legacyNumberString(id));
    }
  }
}

class ListEvent extends Event {
  /// 覆盖整个列表数据
  Future<void> list_data_overwrite(Map<String, dynamic> listData, [bool isRemote = false]) async {
    final userList = legacyProperty(listData, 'userList');
    _fixListIdType(userList);
    final oldIds = lm.userLists.map((l) => l['id']).toList();
    if (userList is! List) throw LegacyTypeError('userList.map is not a function');
    final changedIds = lm.listDataOverwrite(listData);
    await _updateUserList(lm.userLists);
    final removedList = oldIds.where((id) => !lm.allMusicList.containsKey(id)).toList();
    if (removedList.isNotEmpty) await data.removeListMusics(removedList);
    final allListIds = [ListIds.defaultList, ListIds.love, ...lm.userLists.map((l) => l['id'])];
    if (changedIds.contains(ListIds.temp)) allListIds.add(ListIds.temp);
    await data.saveListMusics(allListIds.map((id) => (id: id, musics: lm.allMusicList[id] ?? <MusicInfo>[])).toList());
    appEvent.myListMusicUpdate(changedIds);
    emit('list_data_overwrite', [listData, isRemote]);
    _checkListExist(changedIds);
  }

  /// 批量创建列表
  Future<void> list_create(int position, List<Map<String, dynamic>> lists, [bool isRemote = false]) async {
    _fixListIdType(lists);
    for (final list in lists) {
      lm.userListCreate({...list, 'position': position});
    }
    await _updateUserList(lm.userLists);
    emit('list_create', [position, lists, isRemote]);
  }

  /// 批量删除列表及列表内歌曲
  Future<void> list_remove(List<dynamic> ids, [bool isRemote = false]) async {
    final changedIds = lm.userListsRemove(ids);
    await _updateUserList(lm.userLists);
    await data.removeListMusics(ids);
    emit('list_remove', [ids, isRemote]);
    appEvent.myListMusicUpdate(changedIds);
    _checkListExist(changedIds);
  }

  /// 批量更新列表信息
  Future<void> list_update(List<Map<String, dynamic>> lists, [bool isRemote = false]) async {
    lm.userListsUpdate(lists);
    await _updateUserList(lm.userLists);
    emit('list_update', [lists, isRemote]);
  }

  /// 批量更新列表位置
  Future<void> list_update_position(int position, List<String> ids, [bool isRemote = false]) async {
    lm.userListsUpdatePosition(position, ids);
    await _updateUserList(lm.userLists);
    emit('list_update_position', [position, ids, isRemote]);
  }

  /// 覆盖列表内歌曲
  Future<void> list_music_overwrite(dynamic listId, List<MusicInfo> musicInfos, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicOverwrite(listId, musicInfos);
    await checkUpdateList(changedIds);
    emit('list_music_overwrite', [listId, musicInfos, isRemote]);
  }

  /// 批量添加歌曲到列表
  Future<void> list_music_add(dynamic listId, List<MusicInfo> musicInfos, dynamic addMusicLocationType, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicAdd(listId, musicInfos, addMusicLocationType);
    await checkUpdateList(changedIds);
    emit('list_music_add', [listId, musicInfos, addMusicLocationType, isRemote]);
  }

  /// 批量移动歌曲
  Future<void> list_music_move(dynamic fromId, dynamic toId, List<MusicInfo> musicInfos, dynamic addMusicLocationType, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicMove(fromId, toId, musicInfos, addMusicLocationType);
    await checkUpdateList(changedIds);
    emit('list_music_move', [fromId, toId, musicInfos, addMusicLocationType, isRemote]);
  }

  /// 批量移除歌曲
  Future<void> list_music_remove(dynamic listId, List<dynamic> ids, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicRemove(listId, ids);
    await checkUpdateList(changedIds);
    emit('list_music_remove', [listId, ids, isRemote]);
  }

  /// 批量更新歌曲信息  musicInfos: [{id: listId, musicInfo}]
  Future<void> list_music_update(List<Map<String, dynamic>> musicInfos, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicUpdateInfo(musicInfos);
    await checkUpdateList(changedIds);
    emit('list_music_update', [musicInfos, isRemote]);
  }

  /// 清空列表内的歌曲
  Future<void> list_music_clear(List<String> ids, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicClear(ids);
    await checkUpdateList(changedIds);
    emit('list_music_clear', [ids, isRemote]);
  }

  /// 批量更新歌曲位置
  Future<void> list_music_update_position(dynamic listId, num position, List<dynamic> ids, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicUpdatePosition(listId, position, ids);
    await checkUpdateList(changedIds);
    emit('list_music_update_position', [listId, position, ids, isRemote]);
  }
}

final listEvent = ListEvent();
