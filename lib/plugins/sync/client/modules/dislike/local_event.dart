import 'dart:async';

import '../../../constants.dart';
import '../../../dislike_event.dart';
import '../../socket.dart';

void Function()? _unregisterLocalListAction;

/// 把本地的「不喜欢」变更推送给服务端；推送失败则标记模块未就绪并以 failed 关闭连接。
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

/// 停止推送本地变更。
void unregisterEvent() {
  _unregisterLocalListAction?.call();
  _unregisterLocalListAction = null;
}
