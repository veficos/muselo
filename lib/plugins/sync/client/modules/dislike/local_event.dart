import 'dart:async';

import '../../../constants.dart';
import '../../../dislike_event.dart';
import '../../socket.dart';

void Function()? _unregisterLocalListAction;

void registerEvent(SyncSocket socket) {
  unregisterEvent();
  _unregisterLocalListAction = registerDislikeActionEvent((action) {
    if (socket.moduleReadys?.dislike != true) return null;
    unawaited(socket.remoteQueueDislike.invoke(['onDislikeSyncAction'], [action]).then((_) {}).catchError((Object err) {
      socket.moduleReadys!.dislike = false;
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
