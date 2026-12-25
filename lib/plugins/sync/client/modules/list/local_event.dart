import 'dart:async';

import '../../../constants.dart';
import '../../../list_event.dart';
import '../../socket.dart';

void Function()? _unregisterLocalListAction;

/// 把本地歌单变更推送给服务端；推送失败则标记模块未就绪并以 failed 关闭连接。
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

/// 停止推送本地变更。
void unregisterEvent() {
  _unregisterLocalListAction?.call();
  _unregisterLocalListAction = null;
}
