/// 同步协议用到的固定消息与错误码；错误码同时作为异常消息和界面状态文本。
class SyncCode {
  static const helloMsg = 'Hello~::^-^::~v4~';
  static const idPrefix = 'OjppZDo6';
  static const authMsg = 'muselo auth::';
  static const msgBlockedIp = 'Blocked IP';
  static const msgConnect = 'muselo connect';

  static const authFailed = 'Auth failed';
  static const missingAuthCode = 'Missing auth code';
  static const getServiceIdFailed = 'Get service id failed';
  static const connectServiceFailed = 'Connect service failed';
  static const connecting = 'Connecting...';
  static const lowServiceVersion = 'Sync server version too low, please upgrade server to latest';
  static const highServiceVersion = 'Sync server version too high, please upgrade app to latest';
}

/// 同步连接的 WebSocket 关闭码：normal 为主动断开，failed 为出错断开，两者都不会自动重连。
class SyncCloseCode {
  static const normal = 1000;
  static const failed = 4100;
}
