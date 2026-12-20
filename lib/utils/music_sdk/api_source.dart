import '../../config/global_data.dart';
import '../../store/setting/state.dart';
import '../legacy_error.dart';
import '../legacy_string.dart';
import '../legacy_undefined.dart';
import 'base.dart';

/// 内置接口源信息（原项目为空列表）
const List<Map<String, dynamic>> apiSourceInfo = [];

final Map<String, Map<String, List<String>>> supportQuality = {
  for (final api in apiSourceInfo)
    api['id'] as String: (api['supportQualitys'] as Map).map(
      (k, v) => MapEntry(k as String, (v as List).cast<String>()),
    ),
};

final Map<String, dynamic> _apiList = {};

/// 音频源负责的平台（有声书、视频音频）；其余平台由音乐源负责。
/// 音乐源同时只运行一个脚本；音频源全部脚本同时运行，各自负责自己声明的平台。
const audioApiSources = {'bi', 'ty'};

/// 源种类：`music`（音乐源，提供播放地址）、`audio`（音频源，提供 Bilibili、听友FM 的播放地址）
/// 与 `platform`（平台源，提供搜索、歌单、排行榜、评论、歌手、歌词、封面等平台接口）。
const userApiKinds = ['music', 'audio', 'platform'];

/// 同时运行全部脚本的种类（音乐源同时只运行一个）。
const multiScriptKinds = ['audio', 'platform'];

/// 播放地址由哪类源负责：平台 [source] 属于音频源还是音乐源。
String userApiKindOfSource(String source) => audioApiSources.contains(source) ? 'audio' : 'music';

/// 源脚本信息（脚本头 `@type audio` / `@type platform`）所属种类；缺省为音乐源。
String userApiKindOf(Map<dynamic, dynamic>? info) => switch (info?['type']?.toString()) {
      'audio' => 'audio',
      'platform' => 'platform',
      _ => 'music',
    };


/// 返回提供 getMusicUrl/getLyric/getPic 的 api 对象（UserApi 源为 muselo.apis[source]）
dynamic apis(String source) {
  // 音频源的平台（Bilibili、听友FM）总是由正在运行的音频源脚本提供
  if (userApiKindOfSource(source) == 'audio') return legacyProperty(muselo.apis, source);
  final apiSource = settingState.setting['common.apiSource']?.toString() ?? '';
  if (RegExp(r'^user_api').hasMatch(apiSource)) {
    return legacyProperty(muselo.apis, source);
  }
  final api = _apiList['${apiSource}_api_$source'];
  if (api != null) return api;
  throw LegacyError('Api is not found');
}

/// 接口源 api 对象（对应 JS 中 `apis[source] = { getMusicUrl, getLyric, getPic }`）
class SourceApi implements LegacyPropertyObject {
  Function? getMusicUrl;
  CancelableResult<dynamic> Function(Map<String, dynamic> songInfo)? getLyric;
  CancelableResult<dynamic> Function(Map<String, dynamic> songInfo)? getPic;

  @override
  dynamic readProperty(String key) => switch (key) {
    'getMusicUrl' => getMusicUrl ?? legacyUndefined,
    'getLyric' => getLyric ?? legacyUndefined,
    'getPic' => getPic ?? legacyUndefined,
    _ => legacyUndefined,
  };
}

/// Resolve the method before evaluating its arguments, as JS member calls do.
/// A missing receiver fails here; a non-callable method fails only when called,
/// after argument evaluation. Successful functions retain their identity.
Function sourceApiMethod(String source, String method) {
  final api = apis(source);
  if (legacyNullish(api)) {
    throw LegacyError(
      "Cannot read property '$method' of ${legacyString(api)}",
      name: 'TypeError',
    );
  }
  final fn = legacyProperty(api, method);
  if (fn is Function) return fn;
  return (dynamic songInfo, [dynamic type = legacyUndefined]) {
    throw LegacyError(
      '${legacyString(fn)} is not a function',
      name: 'TypeError',
    );
  };
}
