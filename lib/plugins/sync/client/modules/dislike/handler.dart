import '../../../../../core/sync.dart' show removeSyncModeEvent, selectSyncMode;
import '../../../../../models/types.dart';
import '../../../../../utils/crypto_utils.dart' show toMD5;
import '../../../../../utils/dislike_manage.dart' show trimDislikeRules;
import '../../../dislike_event.dart';
import '../../../log.dart';
import '../../socket.dart';
import '../../../../../utils/legacy_undefined.dart';
import 'local_event.dart';

void _logInfo(String eventName, [bool success = false]) {
  log.info(
    '[$eventName]${eventName.replaceFirst('list:sync:list_sync_', '').replaceAll('_', ' ')}${success ? ' success' : ''}',
  );
}

final Map<String, Function> handler = {
  'onDislikeSyncAction': (SyncSocket socket, dynamic action) async {
    if (socket.moduleReadys?.dislike != true) return legacyUndefined;
    await handleRemoteDislikeAction(asMap(action));
    return legacyUndefined;
  },
  'dislike_sync_get_md5': (SyncSocket socket) async {
    _logInfo('dislike:sync:dislike_sync_get_md5');
    return toMD5(trimDislikeRules(await getLocalDislikeData()));
  },
  'dislike_sync_get_sync_mode': (SyncSocket socket) async {
    _logInfo('dislike:sync:dislike_sync_get_sync_mode');
    final unsubscribe = socket.onClose((_) {
      removeSyncModeEvent();
    });
    return selectSyncMode(
      socket.data.keyInfo.serverName,
      'dislike',
    ).whenComplete(unsubscribe);
  },
  'dislike_sync_get_list_data': (SyncSocket socket) async {
    _logInfo('dislike:sync:dislike_sync_get_list_data');
    return getLocalDislikeData();
  },
  'dislike_sync_set_list_data': (SyncSocket socket, dynamic data) async {
    _logInfo('dislike:sync:dislike_sync_set_list_data');
    await setLocalDislikeData((data ?? '').toString());
    return legacyUndefined;
  },
  'dislike_sync_finished': (SyncSocket socket) async {
    _logInfo('dislike:sync:finished');
    socket.moduleReadys!.dislike = true;
    registerEvent(socket);
    socket.onClose((_) {
      unregisterEvent();
    });
    return legacyUndefined;
  },
};
