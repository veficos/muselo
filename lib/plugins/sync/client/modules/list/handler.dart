import '../../../../../core/sync.dart' show removeSyncModeEvent, selectSyncMode;
import '../../../../../models/types.dart';
import '../../../../../utils/crypto_utils.dart' show toMD5;
import '../../../list_event.dart';
import '../../../log.dart';
import '../../../utils.dart' show jsonStringify;
import '../../socket.dart';
import '../../../../../utils/legacy_undefined.dart';
import 'local_event.dart';

void _logInfo(String eventName, [bool success = false]) {
  log.info(
    '[$eventName]${eventName.replaceFirst('list:sync:list_sync_', '').replaceAll('_', ' ')}${success ? ' success' : ''}',
  );
}

/// 歌单同步模块供服务端远程调用的方法。
///
/// 服务端通过 get_md5、get_sync_mode、get/set_list_data 比对并合并数据，完成后调用 finished；
/// 之后双方通过 onListSyncAction 实时互推变更。第一个参数总是当前 [SyncSocket]。
final Map<String, Function> handler = {
  'onListSyncAction': (SyncSocket socket, dynamic action) async {
    if (socket.moduleReadys?.list != true) return legacyUndefined;
    await handleRemoteListAction(asMap(action));
    return legacyUndefined;
  },
  'list_sync_get_md5': (SyncSocket socket) async {
    _logInfo('list:sync:list_sync_get_md5');
    return toMD5(jsonStringify(await getLocalListData()));
  },
  'list_sync_get_sync_mode': (SyncSocket socket) async {
    _logInfo('list:sync:list_sync_get_sync_mode');
    final unsubscribe = socket.onClose((_) {
      removeSyncModeEvent();
    });
    return selectSyncMode(
      socket.data.keyInfo.serverName,
      'list',
    ).whenComplete(unsubscribe);
  },
  'list_sync_get_list_data': (SyncSocket socket) async {
    _logInfo('list:sync:list_sync_get_list_data');
    return getLocalListData();
  },
  'list_sync_set_list_data': (SyncSocket socket, dynamic data) async {
    _logInfo('list:sync:list_sync_set_list_data');
    await setLocalListData(asMap(data));
    return legacyUndefined;
  },
  'list_sync_finished': (SyncSocket socket) async {
    _logInfo('list:sync:finished');
    socket.moduleReadys!.list = true;
    registerEvent(socket);
    socket.onClose((_) {
      unregisterEvent();
    });
    return legacyUndefined;
  },
};
