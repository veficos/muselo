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

/// 返回提供 getMusicUrl/getLyric/getPic 的 api 对象（UserApi 源为 muselo.apis[source]）
dynamic apis(String source) {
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
