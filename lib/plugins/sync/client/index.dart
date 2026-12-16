import '../../../store/sync/state.dart' show SyncStatus;
import '../constants.dart';
import '../log.dart';
import '../message2call.dart' show errorMessage;
import 'auth.dart';
import 'client.dart' as socket_client;
import 'utils.dart';

export 'client.dart' show getStatus;

int _connectId = 0;

Future<void> _handleConnect(dynamic host, [String? authCode]) async {
  final id = _connectId;
  final urlInfo = parseUrl(host);
  await disconnectServer(false);
  if (id != _connectId) return;
  final keyInfo = await handleAuth(urlInfo, authCode);
  if (id != _connectId) return;
  socket_client.connect(urlInfo, keyInfo);
}

Future<void> _handleDisconnect() async {
  await socket_client.disconnect();
}

/// 连接同步服务  host: 如 http://192.168.1.2:9527；authCode: 首次连接的连接码
/// 失败时 Future 以 Exception(message) 结束，同时 sync status message 被设置为错误信息（SyncCode.*）
Future<void> connectServer(dynamic host, [String? authCode]) async {
  socket_client.sendSyncStatus(SyncStatus(status: false, message: SyncCode.connecting));
  final id = _connectId;
  try {
    await _handleConnect(host, authCode);
  } catch (err) {
    if (id != _connectId) return;
    final message = errorMessage(err);
    socket_client.sendSyncStatus(SyncStatus(status: false, message: message));
    switch (message) {
      case SyncCode.connectServiceFailed:
      case SyncCode.missingAuthCode:
        break;
      default:
        log.r_warn(message);
        break;
    }
    rethrow;
  }
}

Future<void> disconnectServer([bool isResetStatus = true]) async {
  try {
    await _handleDisconnect();
    log.info('disconnect...');
    if (isResetStatus) {
      _connectId++;
      socket_client.sendSyncStatus(SyncStatus(status: false, message: ''));
    }
  } catch (err) {
    log.error('disconnect error: ${errorMessage(err)}');
    socket_client.sendSyncMessage(errorMessage(err));
  }
}
