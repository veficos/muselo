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

/// 持久化自建列表并刷新内存状态。
Future<void> _updateUserList(List<Map<String, dynamic>> userLists) async {
  await data.saveUserList(userLists);
  core_list.setUserList([...userLists]);
}

/// 当前选中的列表若在 [changedIds] 中且已不存在，切回默认列表。
void _checkListExist(List<dynamic> changedIds) {
  final index = changedIds.indexOf(listState.activeListId);
  if (index < 0 || listState.allList.any((l) => l['id'] == listState.activeListId)) return;
  core_list.setActiveList(ListIds.defaultList);
}

/// 持久化 [changedIds] 这些列表的歌曲并发出 `myListMusicUpdate`。
Future<void> checkUpdateList(List<dynamic> changedIds) async {
  if (changedIds.isEmpty) return;
  await data.saveListMusics(changedIds.map((id) => (id: id, musics: lm.allMusicList[id] ?? <MusicInfo>[])).toList());
  appEvent.myListMusicUpdate(changedIds);
}

/// 兼容 v2.3.0 之前的版本：当时插入了数字类型的 ID，导致其意外在末尾带上 `.0`；这里把这类 ID 统一转为字符串。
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

/// 「我的列表」的变更入口与事件：每个操作先修改内存数据并持久化，再发出同名事件（带 isRemote，供同步区分来源）。
/// 方法名保持 snake_case，与同步协议中的事件名一致。
class ListEvent extends Event {
  /// 用 [listData] 覆盖全部列表数据，删除已不存在列表的歌曲存储。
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

  /// 在 [position] 处批量创建列表。
  Future<void> list_create(int position, List<Map<String, dynamic>> lists, [bool isRemote = false]) async {
    _fixListIdType(lists);
    for (final list in lists) {
      lm.userListCreate({...list, 'position': position});
    }
    await _updateUserList(lm.userLists);
    emit('list_create', [position, lists, isRemote]);
  }

  /// 批量删除列表及其中的歌曲。
  Future<void> list_remove(List<dynamic> ids, [bool isRemote = false]) async {
    final changedIds = lm.userListsRemove(ids);
    await _updateUserList(lm.userLists);
    await data.removeListMusics(ids);
    emit('list_remove', [ids, isRemote]);
    appEvent.myListMusicUpdate(changedIds);
    _checkListExist(changedIds);
  }

  /// 批量更新列表信息。
  Future<void> list_update(List<Map<String, dynamic>> lists, [bool isRemote = false]) async {
    lm.userListsUpdate(lists);
    await _updateUserList(lm.userLists);
    emit('list_update', [lists, isRemote]);
  }

  /// 把 [ids] 这些列表移到 [position]。
  Future<void> list_update_position(int position, List<String> ids, [bool isRemote = false]) async {
    lm.userListsUpdatePosition(position, ids);
    await _updateUserList(lm.userLists);
    emit('list_update_position', [position, ids, isRemote]);
  }

  /// 覆盖列表中的歌曲。
  Future<void> list_music_overwrite(dynamic listId, List<MusicInfo> musicInfos, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicOverwrite(listId, musicInfos);
    await checkUpdateList(changedIds);
    emit('list_music_overwrite', [listId, musicInfos, isRemote]);
  }

  /// 批量向列表添加歌曲，[addMusicLocationType] 决定加在开头还是末尾。
  Future<void> list_music_add(dynamic listId, List<MusicInfo> musicInfos, dynamic addMusicLocationType, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicAdd(listId, musicInfos, addMusicLocationType);
    await checkUpdateList(changedIds);
    emit('list_music_add', [listId, musicInfos, addMusicLocationType, isRemote]);
  }

  /// 在列表之间批量移动歌曲。
  Future<void> list_music_move(dynamic fromId, dynamic toId, List<MusicInfo> musicInfos, dynamic addMusicLocationType, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicMove(fromId, toId, musicInfos, addMusicLocationType);
    await checkUpdateList(changedIds);
    emit('list_music_move', [fromId, toId, musicInfos, addMusicLocationType, isRemote]);
  }

  /// 从列表中批量移除歌曲。
  Future<void> list_music_remove(dynamic listId, List<dynamic> ids, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicRemove(listId, ids);
    await checkUpdateList(changedIds);
    emit('list_music_remove', [listId, ids, isRemote]);
  }

  /// 批量更新歌曲信息，[musicInfos] 元素形如 `{id: 列表 id, musicInfo}`。
  Future<void> list_music_update(List<Map<String, dynamic>> musicInfos, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicUpdateInfo(musicInfos);
    await checkUpdateList(changedIds);
    emit('list_music_update', [musicInfos, isRemote]);
  }

  /// 清空 [ids] 这些列表中的歌曲。
  Future<void> list_music_clear(List<String> ids, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicClear(ids);
    await checkUpdateList(changedIds);
    emit('list_music_clear', [ids, isRemote]);
  }

  /// 把列表中 [ids] 这些歌曲移到 [position]。
  Future<void> list_music_update_position(dynamic listId, num position, List<dynamic> ids, [bool isRemote = false]) async {
    final changedIds = await lm.listMusicUpdatePosition(listId, position, ids);
    await checkUpdateList(changedIds);
    emit('list_music_update_position', [listId, position, ids, isRemote]);
  }
}

final listEvent = ListEvent();
