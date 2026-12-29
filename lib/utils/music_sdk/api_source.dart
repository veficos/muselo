import '../../config/global_data.dart';
import '../../store/setting/state.dart';
import '../legacy_error.dart';
import '../legacy_string.dart';
import '../legacy_undefined.dart';
import 'base.dart';

/// 由音频源负责播放地址的平台（有声书、视频音频）；其余平台由音乐源负责。
/// 音乐源同一时间只运行一个脚本；音频源的全部脚本同时运行，各自负责自己声明的平台。
const audioApiSources = {'bi', 'ty', 'bs', 'yt', 'qt', 'et'};

/// 有声书平台：一首「歌」是书里的一集，别的平台按歌名搜不到同一集，换源只会换成同名的别的内容，
/// 所以取播放地址、封面与歌词失败时都不换源（付费节目等也就不会被同名歌曲顶替）。
const audiobookSources = {'ty', 'bs', 'yt', 'qt', 'et'};

/// 全部脚本同时运行的源种类（音乐源同一时间只运行一个）。
const multiScriptKinds = ['audio', 'platform'];

/// 平台 [source] 的播放地址由哪类源负责：'audio' 或 'music'。
String userApiKindOfSource(String source) => audioApiSources.contains(source) ? 'audio' : 'music';

/// 源脚本信息所属种类（来自脚本头 `@type audio` / `@type platform`）；缺省为 'music'。
String userApiKindOf(Map<dynamic, dynamic>? info) => switch (info?['type']?.toString()) {
      'audio' => 'audio',
      'platform' => 'platform',
      _ => 'music',
    };


/// 返回平台 [source] 提供 getMusicUrl / getLyric / getPic 的 api 对象，即 `muselo.apis[source]`。
/// 音乐源平台要求当前选中的接口源是自定义源（user_api*），否则抛 [LegacyError]。
dynamic apis(String source) {
  // 音频源的平台总是由正在运行的音频源脚本提供，与接口源设置无关。
  if (userApiKindOfSource(source) == 'audio') return legacyProperty(muselo.apis, source);
  final apiSource = settingState.setting['common.apiSource']?.toString() ?? '';
  if (apiSource.startsWith('user_api')) return legacyProperty(muselo.apis, source);
  throw LegacyError('Api is not found');
}

/// 某个平台的接口源 api 对象，对应原版 JS 的 `apis[source] = { getMusicUrl, getLyric, getPic }`。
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

/// 取 `apis(source)[method]`，与 JS 成员调用一样先解析方法、再求值参数。
/// api 对象不存在时在这里就抛 TypeError；方法不可调用时返回一个调用时才抛错的函数（即参数求值之后才失败）。
/// 能取到的函数原样返回，保持同一性。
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
