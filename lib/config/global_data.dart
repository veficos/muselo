import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier;

/// 应用版本名（显示用）。
const appVersionName = '1.0.0';

/// 播放器服务的初始化状态标记。
class PlayerStatus {
  bool isInitialized = false;
  bool isRegisteredService = false;
  bool isIniting = false;
}

/// 进程级的全局运行时数据（不持久化），通过单例 [muselo] 访问。
///
/// 除常规运行状态外，还负责汇总各类源脚本（音乐源 / 音频源 / 平台源）提供的 api 与音质，并为每类源维护初始化门。
class GlobalData {
  double fontSize = 1;
  String gettingUrlId = '';
  final PlayerStatus playerStatus = PlayerStatus();

  /// 启动时待恢复的上次播放信息（对应旧版 Muselo.Player.SavedPlayInfo）。
  Map<String, dynamic>? restorePlayInfo;
  bool isScreenKeepAwake = false;

  /// 是否在当前歌曲播放完后再停止（定时停止的「等歌曲播完」状态）。
  bool isPlayedStop = false;
  bool isEnableSyncLog = false;
  bool isEnableUserApiLog = false;
  String playerTrackId = '';

  /// 合并后的音质表：平台 → 可用音质（对应旧版 Muselo.QualityList）。
  Map<String, dynamic> qualityList = {};

  /// 合并后的源 api：平台 → api 对象，提供 getMusicUrl / getLyric / getPic（对应旧版 Muselo.UserApi.UserApiSources）。
  Map<String, dynamic> apis = {};

  /// 每类源的初始化门：`music` 对应当前音乐源脚本，`audio` / `platform` 对应该类全部脚本（成功或失败都算完成）。
  /// [apiInitFuture] 的完成值表示是否成功；上一轮尚未完成时 [resetApiInit] 不会换新门。
  final Map<String, _InitGate> _gates = {'music': _InitGate(), 'audio': _InitGate(), 'platform': _InitGate()};

  bool apiInitResolved(String kind) => _gates[kind]!.resolved;
  Future<dynamic> apiInitFuture(String kind) => _gates[kind]!.future;
  void resolveApiInit(String kind, dynamic success) => _gates[kind]!.resolve(success);

  /// 开始新一轮初始化：仅当上一轮已完成时才换上一个新的未完成 Future。
  void resetApiInit(String kind) => _gates[kind]!.reset();

  /// 每类源当前提供的 api 与音质；[apis] / [qualityList] 是音乐源与音频源合并后的结果（音频源同名项覆盖音乐源）。
  final Map<String, Map<String, dynamic>> kindApis = {'music': {}, 'audio': {}};
  final Map<String, Map<String, dynamic>> kindQualityList = {'music': {}, 'audio': {}};

  /// 音频源、平台源中每个脚本提供的 api 与音质：种类 → 脚本 id → 结果。同类脚本按 [scriptOrder] 合并，靠前的优先。
  final Map<String, Map<String, ({Map<String, dynamic> apis, Map<String, dynamic> qualitys})>> scriptApis = {'audio': {}, 'platform': {}};
  final Map<String, List<String>> scriptOrder = {'audio': [], 'platform': []};

  /// 平台源合并后的结果：平台 id → 平台接口（见 music_sdk/platform.dart 的 PlatformDef）。
  Map<String, dynamic> platformApis = {};

  /// 平台源变化（脚本初始化完成、重新加载）时递增；首页、排行榜、搜索据此刷新可用平台。
  final ValueNotifier<int> platformRevision = ValueNotifier(0);

  /// 登记某个脚本的结果并重新合并该类源。
  void setScriptApis(String kind, String id, Map<String, dynamic> apis, Map<String, dynamic> qualitys) {
    scriptApis[kind]![id] = (apis: apis, qualitys: qualitys);
    _mergeScriptApis(kind);
  }

  /// 清空某类源的全部脚本结果并重新合并。
  void clearScriptApis(String kind) {
    scriptApis[kind]!.clear();
    _mergeScriptApis(kind);
  }

  /// 倒序遍历 [scriptOrder] 逐个覆盖，使排在前面的脚本最终胜出。平台源合并后会递增 [platformRevision]。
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

  /// 设置一类源的 api 与音质，并重新计算合并后的 [apis] / [qualityList]。
  void setKindApis(String kind, Map<String, dynamic> kindApi, Map<String, dynamic> qualitys) {
    kindApis[kind] = kindApi;
    kindQualityList[kind] = qualitys;
    apis = {...kindApis['music']!, ...kindApis['audio']!};
    qualityList = {...kindQualityList['music']!, ...kindQualityList['audio']!};
  }

  /// 一次性标记：下次打开我的列表时切到正在播放的列表并定位到当前歌曲，用后即清除。
  bool jumpMyListPosition = false;
  /// 设置页当前选中的分组 id。
  String settingActiveId = 'basic';

  /// 首页分页是否处于静止状态；滑动翻页期间为 false，用于防止误触播放歌曲。
  bool homePagerIdle = true;
}

/// 全局运行时数据单例。
final muselo = GlobalData();

/// 可重复使用的「初始化完成」信号：默认处于已完成（值为 false）状态，[reset] 开启新一轮，[resolve] 只对未完成的一轮生效。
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
