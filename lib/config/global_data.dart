import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier;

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

  /// 每类源的初始化门：`music` 为当前音乐源脚本，`audio` / `platform` 为该类全部脚本（成功或失败都算完成）。
  /// [apiInitFuture] 完成值为是否成功；上一轮未完成时 [resetApiInit] 不换新门。
  final Map<String, _InitGate> _gates = {'music': _InitGate(), 'audio': _InitGate(), 'platform': _InitGate()};

  bool apiInitResolved(String kind) => _gates[kind]!.resolved;
  Future<dynamic> apiInitFuture(String kind) => _gates[kind]!.future;
  void resolveApiInit(String kind, dynamic success) => _gates[kind]!.resolve(success);

  /// 开始新一轮初始化：上一轮已完成时换一个未完成的 Future。
  void resetApiInit(String kind) => _gates[kind]!.reset();

  /// 每类源当前脚本提供的 api 与音质；[apis] / [qualityList] 是音乐源与音频源合并后的结果。
  final Map<String, Map<String, dynamic>> kindApis = {'music': {}, 'audio': {}};
  final Map<String, Map<String, dynamic>> kindQualityList = {'music': {}, 'audio': {}};

  /// 音频源、平台源每个脚本提供的 api 与音质：种类 → 脚本 id → 结果。同类脚本按 [scriptOrder] 合并，靠前的优先。
  final Map<String, Map<String, ({Map<String, dynamic> apis, Map<String, dynamic> qualitys})>> scriptApis = {'audio': {}, 'platform': {}};
  final Map<String, List<String>> scriptOrder = {'audio': [], 'platform': []};

  /// 平台源合并后的结果：平台 id → 平台接口（见 music_sdk/platform.dart 的 PlatformDef）。
  Map<String, dynamic> platformApis = {};

  /// 平台源变化（脚本初始化完成、重新加载）时通知；首页、排行榜、搜索据此刷新可用平台。
  final ValueNotifier<int> platformRevision = ValueNotifier(0);

  void setScriptApis(String kind, String id, Map<String, dynamic> apis, Map<String, dynamic> qualitys) {
    scriptApis[kind]![id] = (apis: apis, qualitys: qualitys);
    _mergeScriptApis(kind);
  }

  void clearScriptApis(String kind) {
    scriptApis[kind]!.clear();
    _mergeScriptApis(kind);
  }

  void _mergeScriptApis(String kind) {
    final merged = <String, dynamic>{};
    final qualitys = <String, dynamic>{};
    for (final id in scriptOrder[kind]!.reversed) {
      final r = scriptApis[kind]![id];
      if (r == null) continue;
      merged.addAll(r.apis);
      qualitys.addAll(r.qualitys);
    }
    if (kind == 'platform') {
      platformApis = merged;
      platformRevision.value++;
    } else {
      setKindApis(kind, merged, qualitys);
    }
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

class _InitGate {
  Future<dynamic> future = Future.value(false);
  bool resolved = true;
  void Function(dynamic success) _resolve = (_) {};

  void resolve(dynamic success) {
    if (!resolved) _resolve(success);
  }

  void reset() {
    if (!resolved) return;
    final completer = Completer<dynamic>();
    future = completer.future;
    resolved = false;
    _resolve = (result) {
      resolved = true;
      if (!completer.isCompleted) completer.complete(result);
    };
  }
}
