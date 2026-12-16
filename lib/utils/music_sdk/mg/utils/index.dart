// ignore_for_file: avoid_print
import '../../../request.dart';
import '../../../legacy_string.dart' show legacyString;
import '../../../legacy_undefined.dart' show LegacyUndefined, legacyProperty;

/// 创建一个适用于MG的Http请求
/// 返回 body.data（若为真值），否则返回 body
Future<dynamic> createHttpFetch(
  String url, [
  RequestOptions? options,
  int retryNum = 0,
]) async {
  if (retryNum > 2) throw Exception('try max num');
  HttpResponse result;
  try {
    result = await httpFetch(url, options).promise;
  } catch (err) {
    print(err);
    return createHttpFetch(url, options, ++retryNum);
  }
  final body = result.body;
  if (result.statusCode != 200) {
    return createHttpFetch(url, options, ++retryNum);
  }
  final firstCode = legacyProperty(body, 'code');
  final code = firstCode is! LegacyUndefined
      ? firstCode
      : legacyProperty(body, 'returnCode');
  if (code != '000000') return createHttpFetch(url, options, ++retryNum);
  final data = legacyProperty(body, 'data');
  if (jsTruthy(data)) return data;

  return body;
}

/// 等价 JS 的 `obj[key]`：对非 Map/List 返回 null（JS 中为 undefined）
dynamic jsGet(dynamic obj, Object key) {
  if (obj is Map) return obj[key];
  if (obj is List && key is int) {
    return key >= 0 && key < obj.length ? obj[key] : null;
  }
  return null;
}

/// JS 真值判断
bool jsTruthy(dynamic v) {
  if (v == null || v is LegacyUndefined || v == false) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// JS `a || b`
dynamic jsOr(dynamic a, dynamic b) => jsTruthy(a) ? a : b;

/// JS 中 `String(v)`
String jsString(dynamic v) => v == null ? 'undefined' : legacyString(v);
