/// SYNC_CODE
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

/// SYNC_CLOSE_CODE
class SyncCloseCode {
  static const normal = 1000;
  static const failed = 4100;
}
