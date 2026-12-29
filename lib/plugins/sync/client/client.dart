import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart' show visibleForTesting;
import '../../../utils/legacy_undefined.dart';
import '../../../utils/legacy_string.dart' show legacyString;

import '../../../core/sync.dart' show setSyncStatus;
import '../../../store/sync/state.dart' show SyncStatus;
import '../../../utils/common.dart' show dateFormat;
import '../../../utils/tools.dart' show toast;
import '../constants.dart';
import '../log.dart';
import '../message2call.dart';
import '../utils.dart' show aesEncrypt, jsonStringify;
import 'socket.dart';
import 'sync/index.dart';
import 'utils.dart';

// 同步服务的 WebSocket 连接：建立加密通道、心跳与断线重连，并把远程调用分发给 sync 模块。

final SyncStatus _status = SyncStatus(status: false, message: '');

/// 更新并广播同步连接状态。
void sendSyncStatus(SyncStatus newStatus) {
  _status.status = newStatus.status;
  _status.message = newStatus.message;
  setSyncStatus(_status);
}

/// 只更新状态消息，连接状态不变。
void sendSyncMessage(String message) {
  _status.message = message;
  setSyncStatus(_status);
}

// 心跳与重连：服务端定期发 ping，超过 31 秒没收到就关闭连接触发重连；
// 重连间隔随失败次数增长，上限 30 秒；连接 120 秒仍未打开按失败处理。
class _HeartbeatTools {
  int failedNum = 0;
  int maxTryNum = 100000;
  int stepMs = 3000;
  Timer? connectTimeout;
  Timer? pingTimeout;
  Timer? delayRetryTimeout;

  void handleOpen() {
    heartbeat();
  }

  void heartbeat() {
    pingTimeout?.cancel();
    pingTimeout = Timer(const Duration(milliseconds: 30000 + 1000), () {
      _client?.close();
    });
  }

  void reConnnect() {
    clearTimeout();
    if (_client == null) return;

    if (++failedNum > maxTryNum) {
      failedNum = 0;
      sendSyncStatus(SyncStatus(status: false, message: 'Connect error'));
      throw Exception('connect error');
    }

    final waitTime = min(2000 + (failedNum / 2).floor() * stepMs, 30000);

    delayRetryTimeout = Timer(Duration(milliseconds: waitTime), () {
      delayRetryTimeout = null;
      final client = _client;
      if (client == null) return;
      // ignore: avoid_print
      print('${dateFormat(DateTime.now())} reconnnect...');
      sendSyncStatus(
        SyncStatus(status: false, message: 'Try reconnnect... ($failedNum)'),
      );
      _connectClient(client.data.urlInfo, client.data.keyInfo);
    });
  }

  void clearTimeout() {
    connectTimeout?.cancel();
    connectTimeout = null;
    delayRetryTimeout?.cancel();
    delayRetryTimeout = null;
    pingTimeout?.cancel();
    pingTimeout = null;
  }

  void connect(SyncSocket socket) {
    connectTimeout = Timer(const Duration(milliseconds: 120 * 1000), () {
      connectTimeout = null;
      if (_client != null) {
        try {
          _client!.close(SyncCloseCode.failed);
        } catch (_) {}
      }
      if (++failedNum > maxTryNum) {
        failedNum = 0;
        sendSyncStatus(SyncStatus(status: false, message: 'Connect error'));
        throw Exception('connect error');
      }
      sendSyncStatus(
        SyncStatus(status: false, message: 'Connect timeout, try reconnect...'),
      );
      reConnnect();
    });
    socket.addOpenListener(() {
      connectTimeout?.cancel();
      connectTimeout = null;
      handleOpen();
    });
    socket.addMessageListener((data) {
      if (data == 'ping') heartbeat();
    });
    socket.addCloseListener((code) {
      switch (code) {
        case SyncCloseCode.normal:
        case SyncCloseCode.failed:
          return;
      }
      reConnnect();
    });
  }
}

final _heartbeatTools = _HeartbeatTools();

SyncSocket? _client;

/// 创建 socket 的工厂，测试时可替换；运行时（包括重连）使用默认实现。
@visibleForTesting
SyncSocket Function(String url) syncSocketFactory = SyncSocket.new;

/// 用认证得到的 [keyInfo] 连接同步服务。
///
/// 收发的消息都经 AES 加解密；服务端调用 finished 时表示同步完成，状态置为已连接。
/// 解密或解析失败时以 failed 关闭连接，非主动关闭会自动重连。
void connect(UrlInfo urlInfo, KeyInfo keyInfo) {
  final client = syncSocketFactory(
    '${urlInfo.wsProtocol}//${urlInfo.hostPath}/socket?i=${Uri.encodeComponent(legacyString(keyInfo.clientId))}&t=${Uri.encodeComponent(aesEncrypt(SyncCode.msgConnect, keyInfo.key))}',
  );
  _client = client;
  client.data = SocketData(keyInfo: keyInfo, urlInfo: urlInfo);
  _heartbeatTools.connect(client);

  var closeEvents = <CloseHandler>[];
  var disconnected = true;

  final message2read = createMsg2call(
    Msg2CallOptions(
      funcsObj: {
        ...callObj,
        'finished': (dynamic socket) {
          toast('Sync connected');
          _client!.isReady = true;
          sendSyncStatus(SyncStatus(status: true, message: ''));
          _heartbeatTools.failedNum = 0;
          return legacyUndefined;
        },
      },
      timeout: 120 * 1000,
      sendMessage: (data) {
        if (disconnected) throw Exception('disconnected');
        encryptMsg(keyInfo, jsonStringify(data))
            .then((data) {
              _client?.send(data);
            })
            .catchError((Object err) {
              log.error('encrypt msg error: ', err);
              _client?.close(SyncCloseCode.failed);
            });
      },
      onCallBeforeParams: (rawArgs) => [_client, ...syncCallArguments(rawArgs)],
      onError: (error, path, groupName) {
        final name = groupName ?? '';
        log.r_error(
          'sync call $name ${path.join('.')} error:',
          errorMessage(error),
        );
      },
    ),
  );

  client.remoteQueueList = message2read.createQueueRemote('list');
  client.remoteQueueDislike = message2read.createQueueRemote('dislike');

  client.addMessageListener((data) {
    if (data == 'ping') return;
    if (data is String) {
      decryptMsg(keyInfo, data)
          .then((data) {
            dynamic syncData;
            try {
              syncData = jsonDecode(data);
            } catch (err) {
              log.error('parse msg error: ', err);
              _client?.close(SyncCloseCode.failed);
              return;
            }
            message2read.message(syncData);
          })
          .catchError((Object error) {
            log.error('decrypt msg error: ', error);
            _client?.close(SyncCloseCode.failed);
          });
    }
  });
  client.onClose = (CloseHandler handler) {
    closeEvents.add(handler);
    return () {
      final index = closeEvents.indexOf(handler);
      if (closeEvents.isNotEmpty) {
        closeEvents.removeAt(index < 0 ? closeEvents.length - 1 : index);
      }
    };
  };

  const initMessage = 'Wait syncing...';
  client.addOpenListener(() {
    log.info('connect');
    _client!.isReady = false;
    _client!.moduleReadys = ModuleReadys();
    disconnected = false;
    sendSyncStatus(SyncStatus(status: false, message: initMessage));
  });
  client.addCloseListener((code) {
    final err = Exception('closed');
    try {
      for (var i = 0; i < closeEvents.length; i++) {
        closeEvents[i](err);
      }
    } catch (e) {
      log.error(errorMessage(e));
    }
    closeEvents = [];
    disconnected = true;
    message2read.destroy();
    switch (code) {
      case SyncCloseCode.normal:
        sendSyncStatus(SyncStatus(status: false, message: ''));
        break;
      case SyncCloseCode.failed:
        if ((_status.message?.isEmpty ?? true) ||
            _status.message == initMessage) {
          sendSyncStatus(SyncStatus(status: false, message: 'failed'));
        }
        break;
    }
  });
  client.addErrorListener((message) {
    sendSyncStatus(SyncStatus(status: false, message: message));
  });
}

/// 主动断开连接，并停止心跳与重连。
Future<void> disconnect() async {
  final client = _client;
  if (client == null) return;
  log.info('disconnecting...');
  client.close(SyncCloseCode.normal);
  _client = null;
  _heartbeatTools.clearTimeout();
  _heartbeatTools.failedNum = 0;
}

/// 当前同步连接状态。
SyncStatus getStatus() => _status;

void _connectClient(UrlInfo urlInfo, KeyInfo keyInfo) =>
    connect(urlInfo, keyInfo);
