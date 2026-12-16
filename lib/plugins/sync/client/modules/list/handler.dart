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
