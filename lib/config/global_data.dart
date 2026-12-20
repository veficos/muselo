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

  /// 音乐源初始化结果：[apiInitPromise] 完成值为是否成功，[apiInitPromiseResolve] 用于完成它
  Future<dynamic> apiInitPromise = Future.value(false);
  bool apiInitPromiseResolved = true;
  void Function(dynamic success) apiInitPromiseResolve = (_) {};

  /// 全部音频源脚本（Bilibili、听友FM 等）都已初始化完（成功或失败），含义同上。
  Future<dynamic> audioApiInitPromise = Future.value(false);
  bool audioApiInitPromiseResolved = true;
  void Function(dynamic success) audioApiInitPromiseResolve = (_) {};

  /// 每类源当前脚本提供的 api 与音质；[apis] / [qualityList] 是两类合并后的结果。
  final Map<String, Map<String, dynamic>> kindApis = {'music': {}, 'audio': {}};
  final Map<String, Map<String, dynamic>> kindQualityList = {'music': {}, 'audio': {}};

  bool apiInitResolved(String kind) => kind == 'audio' ? audioApiInitPromiseResolved : apiInitPromiseResolved;
  Future<dynamic> apiInitFuture(String kind) => kind == 'audio' ? audioApiInitPromise : apiInitPromise;
  void resolveApiInit(String kind, dynamic success) {
    if (kind == 'audio') {
      if (!audioApiInitPromiseResolved) audioApiInitPromiseResolve(success);
    } else {
      if (!apiInitPromiseResolved) apiInitPromiseResolve(success);
    }
  }

  /// 开始新一轮初始化：上一轮已完成时换一个未完成的 Future。
  void resetApiInit(String kind) {
    if (!apiInitResolved(kind)) return;
    final completer = Completer<dynamic>();
    void resolve(dynamic result) {
      if (kind == 'audio') {
        audioApiInitPromiseResolved = true;
      } else {
        apiInitPromiseResolved = true;
      }
      if (!completer.isCompleted) completer.complete(result);
    }

    if (kind == 'audio') {
      audioApiInitPromise = completer.future;
      audioApiInitPromiseResolved = false;
      audioApiInitPromiseResolve = resolve;
    } else {
      apiInitPromise = completer.future;
      apiInitPromiseResolved = false;
      apiInitPromiseResolve = resolve;
    }
  }

  /// 每个音频源脚本提供的 api 与音质；音频源同时运行多个脚本，按 [audioScriptOrder] 合并，靠前的优先。
  final Map<String, ({Map<String, dynamic> apis, Map<String, dynamic> qualitys})> audioScriptApis = {};
  List<String> audioScriptOrder = [];

  void setAudioScriptApis(String id, Map<String, dynamic> scriptApis, Map<String, dynamic> qualitys) {
    audioScriptApis[id] = (apis: scriptApis, qualitys: qualitys);
    _mergeAudioApis();
  }

  void clearAudioScriptApis() {
    audioScriptApis.clear();
    _mergeAudioApis();
  }

  void _mergeAudioApis() {
    final merged = <String, dynamic>{};
    final qualitys = <String, dynamic>{};
    for (final id in audioScriptOrder.reversed) {
      final r = audioScriptApis[id];
      if (r == null) continue;
      merged.addAll(r.apis);
      qualitys.addAll(r.qualitys);
    }
    setKindApis('audio', merged, qualitys);
  }

  /// 设置一类源的 api 与音质并重新合并。
  void setKindApis(String kind, Map<String, dynamic> kindApi, Map<String, dynamic> qualitys) {
    kindApis[kind] = kindApi;
    kindQualityList[kind] = qualitys;
    apis = {...kindApis['music']!, ...kindApis['audio']!};
    qualityList = {...kindQualityList['music']!, ...kindQualityList['audio']!};
  }

  bool jumpMyListPosition = false;
  String settingActiveId = 'basic';

  /// 首页是否正在滚动中，用于防止意外误触播放歌曲
  bool homePagerIdle = true;
}

final muselo = GlobalData();
