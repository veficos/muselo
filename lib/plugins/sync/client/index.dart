import '../../../store/sync/state.dart' show SyncStatus;
import '../constants.dart';
import '../log.dart';
import '../message2call.dart' show errorMessage;
import 'auth.dart';
import 'client.dart' as socket_client;
import 'utils.dart';

export 'client.dart' show getStatus;

// 每次主动断开时加一；进行中的连接发现它变了就放弃，避免断开后又连上。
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

/// 连接同步服务。[host] 形如 http://192.168.1.2:9527，[authCode] 为首次连接时的连接码。
///
/// 失败时重新抛出异常，同时把同步状态消息设为错误信息（SyncCode.*）；期间被主动断开则静默返回。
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

/// 断开同步服务。[isResetStatus] 为 true 时同时作废进行中的连接并清空状态消息。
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
