import 'dart:async';
import 'dart:convert';

import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../utils/legacy_json.dart';
import '../../../utils/legacy_string.dart';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/native_modules/background_timer.dart';
import 'script_fetch.dart';

class ScriptRequest {
  final Future<Map<String, dynamic>> request;
  final void Function() abort;
  ScriptRequest(this.request, this.abort);
}

dynamic _default(Map options, String key, dynamic fallback) {
  final value = legacyProperty(options, key);
  return value is LegacyUndefined ? fallback : value;
}

Map<String, dynamic> _entries(dynamic value) {
  if (legacyNullish(value)) throw ScriptFetchError('Cannot convert ${legacyString(value)} value to object');
  return Map<String, dynamic>.of(legacySongCopy(value));
}

String _formEncode(Map<String, dynamic> value) {
  try {
    return legacyFormEncode(value);
  } on FormatException {
    throw const ScriptFetchError('Malformed encodeURI input');
  } on ArgumentError catch (error) {
    if (error.message == 'Cannot convert object to primitive value') {
      throw const ScriptFetchError('Cannot determine default value of object');
    }
    rethrow;
  }
}

Future<Map<String, dynamic>> _handleRequestData(Map<String, dynamic> input) async {
  final options = Map<String, dynamic>.of(input);
  final method = _default(options, 'method', 'get');
  final credentials = _default(options, 'credentials', 'omit');
  final cache = _default(options, 'cache', 'default');
  final headers = <String, dynamic>{
    'Accept': 'application/json',
    ...legacySongCopy(_default(options, 'headers', const {})),
  };
  for (final key in ['method', 'headers', 'format', 'credentials', 'cache']) {
    options.remove(key);
  }
  if (method is! String) {
    if (legacyNullish(method)) {
      throw ScriptFetchError("Cannot read property 'toLocaleLowerCase' of ${legacyString(method)}");
    }
    final member = legacyProperty(method, 'toLocaleLowerCase');
    final label = member is String ? "'$member'" : member is Map || member is List ? 'Object' : legacyString(member);
    throw ScriptFetchError('$label is not a function');
  }
  if (method.toLowerCase() == 'post' && !legacyTruthy(headers['Content-Type'])) {
    if (legacyTruthy(options['form'])) {
      headers['Content-Type'] = 'application/x-www-form-urlencoded';
      options['body'] = _formEncode(_entries(options['form']));
      options.remove('form');
    } else if (legacyTruthy(options['formData'])) {
      headers['Content-Type'] = 'multipart/form-data';
      _formEncode(_entries(legacyProperty(options, 'form')));
      options['body'] = options['formData'];
      options.remove('formData');
    } else {
      headers['Content-Type'] = 'application/json';
    }
  }
  // 已经是字符串的正文（脚本自己序列化过，常见于要对正文签名的接口）原样发送，不再编码一次——
  // 否则字符串会被包成带引号的 JSON 字符串，服务器收到的内容与签名不符（QQ 音乐 musics.fcg 返回 2000）。
  if (headers['Content-Type'] == 'application/json' && legacyTruthy(options['body']) && options['body'] is! String) {
    options['body'] = legacyJsonEncode(options['body']);
  }
  return {
    ...options,
    'method': method,
    'credentials': credentials,
    'cache': cache,
    'headers': {'User-Agent': scriptUserAgent, ...headers},
  };
}

/// 音源脚本偶尔会用 request 直接 GET 歌曲文件（例如探测链接是否可用）。整个音频转成字符串会让原生侧
/// OutOfMemoryError，所以媒体类型或超过上限的响应不读正文，body 为空字符串，状态码与响应头照常返回。
const maxScriptTextBodyBytes = 8 * 1024 * 1024;

bool skipScriptTextBody(ScriptFetchResponse response) {
  final size = response.nativeBlob?.size;
  if (size != null && size > maxScriptTextBodyBytes) return true;
  var type = '';
  response.headers.forEach((key, value) {
    if (key.toLowerCase() == 'content-type') type = legacyString(value).toLowerCase();
  });
  return type.startsWith('audio/') || type.startsWith('video/');
}

typedef ScriptTimeout = void Function() Function(void Function() callback, dynamic delay);

/// The timer is created before async preparation. Preparation failures leave it
/// pending, as in the original; fetch/body/read errors run the inner finally.
class ScriptHttpClient {
  ScriptHttpClient({required this.fetch, required this.scheduleTimeout,
    this.createSignal = ScriptAbortSignal.new});
  final ScriptFetch fetch;
  final ScriptTimeout scheduleTimeout;
  final ScriptAbortSignal Function() createSignal;

  ScriptRequest request(dynamic url, dynamic input) {
    final options = _entries(input);
    final timeout = _default(options, 'timeout', 13000);
    options.remove('timeout');
    final signal = createSignal();
    var timedOut = false;
    final clear = scheduleTimeout(() {
      timedOut = true;
      signal.abort();
    }, timeout);
    final request = _handleRequestData(options).then((prepared) async {
      final pending = fetch(url, prepared, signal);
      ScriptFetchResponse? response;
      try {
        response = await pending;
        dynamic body;
        if (legacyTruthy(prepared['binary'])) {
          body = {'type': 'Buffer', 'data': base64Decode(await response.base64()).toList()};
        } else {
          if (skipScriptTextBody(response)) {
            body = '';
          } else {
            body = await response.text();
            try { body = legacyJsonDecode(body as String); } catch (_) {}
          }
        }
        return <String, dynamic>{
          'headers': response.headers,
          'body': body,
          'statusCode': response.status,
          'statusMessage': response.statusText,
          'url': response.url,
          'ok': response.ok,
        };
      } finally {
        response?.releaseRequestBody();
        if (!timedOut) clear();
      }
    });
    return ScriptRequest(request, signal.abort);
  }
}

final _client = ScriptHttpClient(
  fetch: scriptFetch,
  scheduleTimeout: (callback, delay) {
    final timer = backgroundTimeoutMilliseconds(delay, callback);
    return timer.cancel;
  },
);

ScriptRequest fetchData(dynamic url, dynamic options) => _client.request(url, options);
