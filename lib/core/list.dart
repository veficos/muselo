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

// 列表操作的统一入口：所有写操作都经 listEvent 发出，由列表事件处理方更新 store、持久化并通知。

/// 用 [data] 覆盖全部列表数据。
Future<void> overwriteListFull(Map<String, dynamic> data) => listEvent.list_data_overwrite(data);

/// 在第 [position] 位插入用户列表。
Future<void> createUserList(int position, List<Map<String, dynamic>> listInfos) => listEvent.list_create(position, listInfos);

/// 移除用户列表及其中的歌曲。
Future<void> removeUserList(List<dynamic> ids) => listEvent.list_remove(ids);

/// 更新用户列表的元数据（名称、来源等）。
Future<void> updateUserList(List<Map<String, dynamic>> listInfos) => listEvent.list_update(listInfos);

/// 调整用户列表顺序：把 [id] 移到用户列表（不含「试听列表」「我的收藏」）中的第 [index] 位。
Future<void> moveUserList(String id, int index) => listEvent.list_update_position(index, [id]);

/// 批量添加歌曲到列表；[addMusicLocationType] 决定加到列表头部还是尾部。
Future<void> addListMusics(dynamic id, List<MusicInfo> musicInfos, dynamic addMusicLocationType) => listEvent.list_music_add(id, musicInfos, addMusicLocationType);

/// 把歌曲从 [fromId] 批量移动到 [toId]。
Future<void> moveListMusics(dynamic fromId, dynamic toId, List<MusicInfo> musicInfos, dynamic addMusicLocationType) =>
    listEvent.list_music_move(fromId, toId, musicInfos, addMusicLocationType);

/// 按歌曲 id 批量删除列表内歌曲。
Future<void> removeListMusics(dynamic listId, List<dynamic> ids) => listEvent.list_music_remove(listId, ids);

/// 批量更新列表内歌曲信息；[infos] 每项为 `{id: 列表id, musicInfo}`。
Future<void> updateListMusics(List<Map<String, dynamic>> infos) => listEvent.list_music_update(infos);

/// 把列表内指定歌曲移动到 [position]。
Future<void> updateListMusicPosition(dynamic listId, num position, List<dynamic> ids) => listEvent.list_music_update_position(listId, position, ids);

/// 用 [musicInfos] 覆盖列表内的全部歌曲。
Future<void> overwriteListMusics(dynamic listId, List<MusicInfo> musicInfos) => listEvent.list_music_overwrite(listId, musicInfos);

/// 覆盖单个列表：[listInfoFull] 为 `{...列表元数据, list}`。试听列表与我的收藏只覆盖歌曲，不改元数据。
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

/// 创建用户列表，可同时加入歌曲。
///
/// 未给 [id] 时按时间戳生成；[position] 小于 0 时追加到末尾，否则插到指定位置并记录位置更新时间。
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

/// 切换当前打开的列表并记住选择。
void setActiveList(dynamic id) {
  if (legacyJsonEqual(listState.activeListId, id)) return;
  list_action.setActiveList(id);
  saveListPrevSelectId(id);
}

/// 用 [lists] 替换 store 中的用户列表（只改内存状态）。
void setUserList(List<Map<String, dynamic>> lists) => list_action.setUserLists(lists);

/// 用 [list] 覆盖临时列表，并把临时列表的来源标记为 [id]。
Future<void> setTempList(String id, List<MusicInfo> list) async {
  await overwriteListMusics(ListIds.temp, list);
  list_action.setTempListMeta({'id': id});
}

/// 设置列表「加载中」状态，供界面显示。
void setFetchingListStatus(dynamic id, bool status) => list_action.setFetchingListStatus(id, status);
