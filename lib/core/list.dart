import '../config/constant.dart';
import '../event/list_event.dart';
import '../models/types.dart';
import '../store/list/action.dart' as list_action;
import '../store/list/state.dart';
import '../store/setting/state.dart';
import '../utils/data.dart';
import '../utils/index.dart';
import '../utils/legacy_undefined.dart';
import '../utils/legacy_string.dart' show legacyJsonEqual;
import '../config/legacy_values.dart';

export '../utils/list_manage.dart' show getUserLists, getListMusics;

/// 覆盖全部列表数据
Future<void> overwriteListFull(Map<String, dynamic> data) => listEvent.list_data_overwrite(data);

/// 添加用户列表
Future<void> createUserList(int position, List<Map<String, dynamic>> listInfos) => listEvent.list_create(position, listInfos);

/// 移除用户列表及列表内歌曲
Future<void> removeUserList(List<dynamic> ids) => listEvent.list_remove(ids);

/// 更新用户列表
Future<void> updateUserList(List<Map<String, dynamic>> listInfos) => listEvent.list_update(listInfos);

/// 调整用户列表的顺序：把 [id] 移到用户列表（不含「试听列表」「我的收藏」）中的第 [index] 位。
Future<void> moveUserList(String id, int index) => listEvent.list_update_position(index, [id]);

/// 批量添加歌曲到列表
Future<void> addListMusics(dynamic id, List<MusicInfo> musicInfos, dynamic addMusicLocationType) => listEvent.list_music_add(id, musicInfos, addMusicLocationType);

/// 跨列表批量移动歌曲
Future<void> moveListMusics(dynamic fromId, dynamic toId, List<MusicInfo> musicInfos, dynamic addMusicLocationType) =>
    listEvent.list_music_move(fromId, toId, musicInfos, addMusicLocationType);

/// 批量删除列表内歌曲
Future<void> removeListMusics(dynamic listId, List<dynamic> ids) => listEvent.list_music_remove(listId, ids);

/// 批量更新列表内歌曲  infos: [{id: listId, musicInfo}]
Future<void> updateListMusics(List<Map<String, dynamic>> infos) => listEvent.list_music_update(infos);

/// 批量移动列表内歌曲的位置
Future<void> updateListMusicPosition(dynamic listId, num position, List<dynamic> ids) => listEvent.list_music_update_position(listId, position, ids);

/// 覆盖列表内的歌曲
Future<void> overwriteListMusics(dynamic listId, List<MusicInfo> musicInfos) => listEvent.list_music_overwrite(listId, musicInfos);

/// 覆盖单个列表  listInfoFull: {...listInfo, list}
Future<void> overwriteList(Map<String, dynamic> listInfoFull) async {
  final id = legacyProperty(listInfoFull, 'id');
  switch (id) {
    case ListIds.defaultList:
    case ListIds.love:
      break;
    default:
      await updateUserList([
        {
          'name': legacyProperty(listInfoFull, 'name'),
          'id': id,
          'source': legacyProperty(listInfoFull, 'source'),
          'sourceListId': legacyProperty(listInfoFull, 'sourceListId'),
          'locationUpdateTime': legacyProperty(listInfoFull, 'locationUpdateTime'),
        }
      ]);
  }
  await overwriteListMusics(id, (legacyProperty(listInfoFull, 'list') as List).cast<MusicInfo>().map(fixNewMusicInfoQuality).toList());
}

/// 创建列表
Future<void> createList({dynamic name = legacyUndefined, dynamic id = legacyUndefined, dynamic list = legacyUndefined, dynamic source = legacyUndefined, dynamic sourceListId = legacyUndefined, int position = -1}) async {
  if (id is LegacyUndefined) id = 'userlist_${DateTime.now().millisecondsSinceEpoch}';
  if (list is LegacyUndefined) list = <MusicInfo>[];
  await createUserList(position < 0 ? listState.userList.length : position, [
    {
      'id': id,
      'name': legacyNullish(name) ? 'list' : name,
      'source': source,
      'sourceListId': sourceListId,
      'locationUpdateTime': position < 0 ? null : DateTime.now().millisecondsSinceEpoch,
    },
  ]);
  if (legacyTruthy(list)) await addListMusics(id, (list as List).cast<MusicInfo>(), settingState.setting['list.addMusicLocationType']);
}

/// 设置当前激活的歌曲列表
void setActiveList(dynamic id) {
  if (legacyJsonEqual(listState.activeListId, id)) return;
  list_action.setActiveList(id);
  saveListPrevSelectId(id);
}

/// 设置歌曲列表
void setUserList(List<Map<String, dynamic>> lists) => list_action.setUserLists(lists);

/// 设置临时列表内歌曲
Future<void> setTempList(String id, List<MusicInfo> list) async {
  await overwriteListMusics(ListIds.temp, list);
  list_action.setTempListMeta({'id': id});
}

void setFetchingListStatus(dynamic id, bool status) => list_action.setFetchingListStatus(id, status);
