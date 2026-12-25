// ignore_for_file: non_constant_identifier_names
import 'dart:async';

import '../../config/constant.dart';
import '../../core/list.dart' show getListMusics;
import '../../event/list_event.dart';
import '../../models/types.dart';
import '../../utils/list_manage.dart' show userLists;
import '../../utils/legacy_undefined.dart' show legacyUndefined;

/// 把一条本地歌单变更 `{action, data}` 发给同步服务。
typedef SendListAction = FutureOr<void> Function(Map<String, dynamic> action);

/// 按固定字段顺序重建歌单信息，缺失的可选字段不输出。
///
/// 字段顺序会影响 JSON 序列化结果，进而影响与服务端比对的数据摘要，所以必须统一。
Map<String, dynamic> buildUserListInfoFull(Map<String, dynamic> info) {
  final result = <String, dynamic>{
    'id': info['id'],
    'name': info['name'],
    'source': info['source'],
    'sourceListId': info['sourceListId'],
    'locationUpdateTime': info['locationUpdateTime'],
    'list': info['list'],
  };
  for (final k in ['source', 'sourceListId', 'locationUpdateTime']) {
    if (!info.containsKey(k)) result.remove(k);
  }
  return result;
}

/// 读取本地全部歌单数据 {defaultList, loveList, userList}，供同步服务比对与合并。
Future<Map<String, dynamic>> getLocalListData() async {
  final results = await Future.wait([
    getListMusics(ListIds.defaultList),
    getListMusics(ListIds.love),
    ...userLists.map((l) => getListMusics(l['id'].toString())),
  ]);
  final userList = results.sublist(2);
  return {
    'defaultList': results[0],
    'loveList': results[1],
    'userList': [
      for (var i = 0; i < userLists.length; i++)
        buildUserListInfoFull({
          ...userLists[i],
          'list': i < userList.length ? userList[i] : legacyUndefined,
        }),
    ],
  };
}

/// 用服务端数据覆盖本地歌单（标记为远程来源，不会再被推回服务端）。
Future<void> setLocalListData(Map<String, dynamic> listData) async {
  await listEvent.list_data_overwrite(listData, true);
}

/// 监听本地歌单变更并转发，返回取消监听的函数。
///
/// 来自远程的变更（isRemote）不转发以免回环；临时列表（[ListIds.temp]）的变更不参与同步。
void Function() registerListActionEvent(SendListAction sendListAction) {
  Future<void> list_data_overwrite(Map<String, dynamic> listData, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendListAction({'action': 'list_data_overwrite', 'data': listData});
  }

  Future<void> list_create(int position, List<Map<String, dynamic>> listInfos, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendListAction({
      'action': 'list_create',
      'data': {'position': position, 'listInfos': listInfos},
    });
  }

  Future<void> list_remove(List<dynamic> ids, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendListAction({'action': 'list_remove', 'data': ids});
  }

  Future<void> list_update(List<Map<String, dynamic>> lists, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendListAction({'action': 'list_update', 'data': lists});
  }

  Future<void> list_update_position(int position, List<String> ids, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendListAction({
      'action': 'list_update_position',
      'data': {'position': position, 'ids': ids},
    });
  }

  Future<void> list_music_overwrite(dynamic listId, List<MusicInfo> musicInfos, [bool isRemote = false]) async {
    if (isRemote || listId == ListIds.temp) return;
    await sendListAction({
      'action': 'list_music_overwrite',
      'data': {'listId': listId, 'musicInfos': musicInfos},
    });
  }

  Future<void> list_music_add(dynamic id, List<MusicInfo> musicInfos, dynamic addMusicLocationType, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendListAction({
      'action': 'list_music_add',
      'data': {'id': id, 'musicInfos': musicInfos, 'addMusicLocationType': addMusicLocationType},
    });
  }

  Future<void> list_music_move(dynamic fromId, dynamic toId, List<MusicInfo> musicInfos, dynamic addMusicLocationType, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendListAction({
      'action': 'list_music_move',
      'data': {'fromId': fromId, 'toId': toId, 'musicInfos': musicInfos, 'addMusicLocationType': addMusicLocationType},
    });
  }

  Future<void> list_music_remove(dynamic listId, List<dynamic> ids, [bool isRemote = false]) async {
    if (isRemote || listId == ListIds.temp) return;
    await sendListAction({
      'action': 'list_music_remove',
      'data': {'listId': listId, 'ids': ids},
    });
  }

  Future<void> list_music_update(List<Map<String, dynamic>> musicInfos, [bool isRemote = false]) async {
    musicInfos = musicInfos.where((item) => item['id'] != ListIds.temp).toList();
    if (isRemote || musicInfos.isEmpty) return;
    await sendListAction({'action': 'list_music_update', 'data': musicInfos});
  }

  Future<void> list_music_clear(List<String> ids, [bool isRemote = false]) async {
    if (isRemote) return;
    await sendListAction({'action': 'list_music_clear', 'data': ids});
  }

  Future<void> list_music_update_position(dynamic listId, num position, List<dynamic> ids, [bool isRemote = false]) async {
    if (isRemote || listId == ListIds.temp) return;
    await sendListAction({
      'action': 'list_music_update_position',
      'data': {'listId': listId, 'position': position, 'ids': ids},
    });
  }

  final handlers = <String, Function>{
    'list_data_overwrite': list_data_overwrite,
    'list_create': list_create,
    'list_remove': list_remove,
    'list_update': list_update,
    'list_update_position': list_update_position,
    'list_music_overwrite': list_music_overwrite,
    'list_music_add': list_music_add,
    'list_music_move': list_music_move,
    'list_music_remove': list_music_remove,
    'list_music_update': list_music_update,
    'list_music_clear': list_music_clear,
    'list_music_update_position': list_music_update_position,
  };
  handlers.forEach(listEvent.on);
  return () => handlers.forEach(listEvent.off);
}

List<String> _strList(dynamic v) => v is List ? v.map((e) => e.toString()).toList() : <String>[];
int _int(dynamic v) => v is num ? v.toInt() : int.tryParse(v.toString()) ?? 0;

/// 把服务端推来的歌单变更 `{action, data}` 应用到本地；未知 action 抛出异常。
Future<void> handleRemoteListAction(Map<String, dynamic> event) async {
  final action = event['action'];
  final dynamic data = event['data'];
  switch (action) {
    case 'list_data_overwrite':
      await listEvent.list_data_overwrite(asMap(data), true);
      break;
    case 'list_create':
      await listEvent.list_create(_int(data['position']), asMapList(data['listInfos']), true);
      break;
    case 'list_remove':
      await listEvent.list_remove(data is List ? data : <dynamic>[], true);
      break;
    case 'list_update':
      await listEvent.list_update(asMapList(data), true);
      break;
    case 'list_update_position':
      await listEvent.list_update_position(_int(data['position']), _strList(data['ids']), true);
      break;
    case 'list_music_add':
      await listEvent.list_music_add(data['id'], asMapList(data['musicInfos']), data['addMusicLocationType'], true);
      break;
    case 'list_music_move':
      await listEvent.list_music_move(data['fromId'].toString(), data['toId'].toString(), asMapList(data['musicInfos']), data['addMusicLocationType'], true);
      break;
    case 'list_music_remove':
      await listEvent.list_music_remove(data['listId'].toString(), data['ids'] as List<dynamic>, true);
      break;
    case 'list_music_update':
      await listEvent.list_music_update(asMapList(data), true);
      break;
    case 'list_music_update_position':
      await listEvent.list_music_update_position(data['listId'].toString(), _int(data['position']), data['ids'] is List ? List<dynamic>.from(data['ids']) : <dynamic>[], true);
      break;
    case 'list_music_overwrite':
      await listEvent.list_music_overwrite(data['listId'].toString(), asMapList(data['musicInfos']), true);
      break;
    case 'list_music_clear':
      await listEvent.list_music_clear(_strList(data), true);
      break;
    default:
      throw Exception('unknown list sync action');
  }
}
