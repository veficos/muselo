
import '../config/global_data.dart';
import '../config/legacy_values.dart' show legacyPrimitiveEqual;
import '../event/state_event.dart';
import '../store/setting/state.dart';
import '../utils/frame.dart';
import '../utils/legacy_string.dart' show legacyString;
import '../utils/music_sdk/api_source.dart' show apiSourceInfo, supportQuality, userApiKindOf;
import '../store/user_api/index.dart' as user_api;
import 'common.dart';
import 'user_api.dart';

/// 切换音乐源。音频源不用切换：全部音频源脚本同时运行（见 [reloadAudioSources]）。
void setApiSource(dynamic apiId) {
  muselo.resetApiInit('music');
  final apiKey = legacyString(apiId);
  if (RegExp(r'^user_api').hasMatch(apiKey)) {
    setUserApi(apiKey).catchError((Object err) {
      muselo.resolveApiInit('music', false);
      // ignore: avoid_print
      print(err);
      final api = apiSourceInfo
          .where((api) => api['disabled'] != true)
          .firstOrNull;
      if (api == null) return;
      if (!legacyPrimitiveEqual(
        api['id'],
        settingState.setting['common.apiSource'],
      ))
        setApiSource(api['id']);
    });
  } else {
    destroyUserApi();
    muselo.setKindApis('music', {}, supportQuality[apiKey] ?? {});
    muselo.resolveApiInit('music', true);
  }

  if (!legacyPrimitiveEqual(apiId, settingState.setting['common.apiSource'])) {
    updateSetting({'common.apiSource': apiId});
    requestAnimationFrame(() {
      stateEvent.apiSourceUpdated(apiId);
    });
  }
}

/// 按源列表校正音乐源的选择。
///
/// 旧版本只有音乐源：用户可能把音频源脚本（如听友FM）选成了音乐源，这里改用第一个音乐源脚本
/// （音频源脚本本身会作为音频源运行）；选中的音乐源被删除时也改用第一个。
dynamic resolveMusicApiSource(dynamic music) {
  final list = user_api.state.list;
  final info = list.where((a) => a['id'] == music).firstOrNull;
  final broken = info == null ? legacyString(music).startsWith('user_api') : userApiKindOf(info) == 'audio';
  if (!broken) return music;
  return list.where((a) => userApiKindOf(a) == 'music').firstOrNull?['id']?.toString() ?? '';
}

/// 启动时初始化音乐源，并启动全部音频源与平台源脚本。
void initApiSources(Map<String, dynamic> setting) {
  onAudioReclassified = setApiSource;
  setApiSource(resolveMusicApiSource(setting['common.apiSource']));
  reloadAudioSources();
  reloadPlatformSources();
}

/// 源列表变化后（仓库更新、导入、删除源）校正音乐源并同步音频源与平台源；
/// [reload] 中的源即使仍在使用也重新初始化。
void reconcileApiSources({Iterable<String> reload = const []}) {
  final current = settingState.setting['common.apiSource'];
  final music = resolveMusicApiSource(current);
  if (!legacyPrimitiveEqual(current, music) || reload.contains(music)) setApiSource(music);
  syncScriptSources(reload: reload);
}
