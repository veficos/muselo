import 'dart:async';

import '../../../constants.dart';
import '../../../list_event.dart';
import '../../socket.dart';

void Function()? _unregisterLocalListAction;

void registerEvent(SyncSocket socket) {
  unregisterEvent();
  _unregisterLocalListAction = registerListActionEvent((action) {
    if (socket.moduleReadys?.list != true) return null;
    unawaited(socket.remoteQueueList.invoke(['onListSyncAction'], [action]).then((_) {}).catchError((Object err) {
      socket.moduleReadys!.list = false;
      socket.close(SyncCloseCode.failed);
      // ignore: avoid_print
      print(err);
    }));
    return null;
  });
}

void unregisterEvent() {
  _unregisterLocalListAction?.call();
  _unregisterLocalListAction = null;
}
