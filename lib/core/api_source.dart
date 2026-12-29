
import '../config/global_data.dart';
import '../config/legacy_values.dart' show legacyPrimitiveEqual;
import '../event/state_event.dart';
import '../store/setting/state.dart';
import '../utils/frame.dart';
import '../utils/legacy_string.dart' show legacyString;
import '../utils/music_sdk/api_source.dart' show userApiKindOf;
import '../store/user_api/index.dart' as user_api;
import 'common.dart';
import 'user_api.dart';

/// 切换音乐源并持久化到设置 `common.apiSource`。
///
/// `user_api*` 开头的 id 加载对应的自定义源脚本，其他值表示不使用音乐源脚本。完成后解析 'music' 初始化门；
/// 设置值变化时在下一帧广播 apiSourceUpdated。音频源无需切换：所有音频源脚本同时运行（见 [reloadAudioSources]）。
void setApiSource(dynamic apiId) {
  muselo.resetApiInit('music');
  final apiKey = legacyString(apiId);
  if (RegExp(r'^user_api').hasMatch(apiKey)) {
    setUserApi(apiKey).catchError((Object err) {
      muselo.resolveApiInit('music', false);
      // ignore: avoid_print
      print(err);
    });
  } else {
    destroyUserApi();
    muselo.setKindApis('music', {}, {});
    muselo.resolveApiInit('music', true);
  }

  if (!legacyPrimitiveEqual(apiId, settingState.setting['common.apiSource'])) {
    updateSetting({'common.apiSource': apiId});
    requestAnimationFrame(() {
      stateEvent.apiSourceUpdated(apiId);
    });
  }
}

/// 按当前源列表校正音乐源的选择，返回应使用的音乐源 id（没有可用音乐源时为空字符串）。
///
/// 旧版本只有音乐源，用户可能把音频源脚本（如听友FM）选成了音乐源，这时改用第一个音乐源脚本
/// （音频源脚本本身仍会作为音频源运行）；选中的音乐源已被删除时同样改用第一个。
dynamic resolveMusicApiSource(dynamic music) {
  final list = user_api.state.list;
  final info = list.where((a) => a['id'] == music).firstOrNull;
  final broken = info == null ? legacyString(music).startsWith('user_api') : userApiKindOf(info) == 'audio';
  if (!broken) return music;
  return list.where((a) => userApiKindOf(a) == 'music').firstOrNull?['id']?.toString() ?? '';
}

/// 启动时初始化音乐源，并启动全部音频源与平台源脚本。音频源被重新归类时会回调 [setApiSource]。
void initApiSources(Map<String, dynamic> setting) {
  onAudioReclassified = setApiSource;
  setApiSource(resolveMusicApiSource(setting['common.apiSource']));
  reloadAudioSources();
  reloadPlatformSources();
}

/// 源列表变化后（仓库更新、导入、删除源）校正音乐源，并同步音频源与平台源。
/// [reload] 中的源即使仍在使用也会重新初始化。
void reconcileApiSources({Iterable<String> reload = const []}) {
  final current = settingState.setting['common.apiSource'];
  final music = resolveMusicApiSource(current);
  if (!legacyPrimitiveEqual(current, music) || reload.contains(music)) setApiSource(music);
  syncScriptSources(reload: reload);
}
