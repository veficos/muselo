import 'dart:async';

const appVersionName = '1.0.0';

/// 部分音源接口的签名请求头按上游客户端版本号计算（见 utils/request.dart）。
/// 应用自身版本号改为 Muselo 独立编号后，签名仍固定使用上游协议版本，避免接口校验失败。
const legacyProtocolVersion = '1.9.4';

class PlayerStatus {
  bool isInitialized = false;
  bool isRegisteredService = false;
  bool isIniting = false;
}

class GlobalData {
  double fontSize = 1;
  String gettingUrlId = '';
  final PlayerStatus playerStatus = PlayerStatus();

  /// Muselo.Player.SavedPlayInfo
  Map<String, dynamic>? restorePlayInfo;
  bool isScreenKeepAwake = false;

  /// 是否播放完后退出应用
  bool isPlayedStop = false;
  bool isEnableSyncLog = false;
  bool isEnableUserApiLog = false;
  String playerTrackId = '';

  /// Muselo.QualityList  source -> qualitys
  Map<String, dynamic> qualityList = {};

  /// Muselo.UserApi.UserApiSources: source -> api 对象（提供 getMusicUrl/getLyric/getPic）
  Map<String, dynamic> apis = {};

  /// 音源初始化结果：[apiInitPromise] 完成值为是否成功，[apiInitPromiseResolve] 用于完成它
  Future<dynamic> apiInitPromise = Future.value(false);
  bool apiInitPromiseResolved = true;
  void Function(dynamic success) apiInitPromiseResolve = (_) {};

  bool jumpMyListPosition = false;
  String settingActiveId = 'basic';

  /// 首页是否正在滚动中，用于防止意外误触播放歌曲
  bool homePagerIdle = true;
}

final muselo = GlobalData();
