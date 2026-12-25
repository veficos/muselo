import 'dart:async';
import 'dart:convert';

import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../utils/legacy_json.dart';
import '../../../utils/legacy_string.dart';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/native_modules/background_timer.dart';
import 'script_fetch.dart';

// 音源脚本 `request()` 的宿主实现：按原版 JS 的规则整理请求参数、处理超时，并把响应转换成脚本期望的形状。
// 各种报错文案都刻意与原版（RN/Hermes）保持一致，脚本可能依赖它们。

/// 一个进行中的脚本请求：[request] 完成时给出响应 Map，[abort] 取消请求。
class ScriptRequest {
  final Future<Map<String, dynamic>> request;
  final void Function() abort;
  ScriptRequest(this.request, this.abort);
}

/// 模拟 JS 解构默认值：只有 undefined（键不存在）才用 [fallback]，显式 null 保留。
dynamic _default(Map options, String key, dynamic fallback) {
  final value = legacyProperty(options, key);
  return value is LegacyUndefined ? fallback : value;
}

/// 模拟 JS 的对象展开；null/undefined 抛与 JS 相同的错误。
Map<String, dynamic> _entries(dynamic value) {
  if (legacyNullish(value)) throw ScriptFetchError('Cannot convert ${legacyString(value)} value to object');
  return Map<String, dynamic>.of(legacySongCopy(value));
}

/// 表单编码，并把 Dart 异常翻译成 JS 里对应的错误文案。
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

/// 整理脚本传入的请求选项：补默认值，POST 时按 form/formData/JSON 推断 Content-Type 并编码正文。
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
  // 已经是字符串的正文（脚本自己序列化过，常见于要对正文签名的接口）原样发送，不能再编码一次：
  // 否则会被包成带引号的 JSON 字符串，服务器收到的内容与签名不符（QQ 音乐 musics.fcg 会返回 2000）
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

/// 文本正文的大小上限（8 MiB）。
///
/// 音源脚本偶尔会用 request 直接 GET 歌曲文件（例如探测链接是否可用），把整个音频转成字符串太占内存，
/// 所以音视频类型或超过上限的响应不读正文，body 为空字符串，状态码与响应头照常返回。
const maxScriptTextBodyBytes = 8 * 1024 * 1024;

/// 响应是否为音视频类型（不读正文）。
bool skipScriptTextBody(ScriptFetchResponse response) {
  var type = '';
  response.headers.forEach((key, value) {
    if (key.toLowerCase() == 'content-type') type = legacyString(value).toLowerCase();
  });
  return type.startsWith('audio/') || type.startsWith('video/');
}

/// 安排超时回调并返回取消函数；[delay] 为毫秒。
typedef ScriptTimeout = void Function() Function(void Function() callback, dynamic delay);

/// 脚本请求客户端，[fetch] 与 [scheduleTimeout] 可替换以便测试。
///
/// 超时定时器在异步整理参数之前就创建（默认 13 秒）。整理参数失败时定时器保持挂起，与原版一致；
/// fetch、读取正文出错则会走内层 finally 取消定时器。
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
            // 正文能解析成 JSON 就交给脚本对象，否则保留字符串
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

/// 发起一次脚本请求。
ScriptRequest fetchData(dynamic url, dynamic options) => _client.request(url, options);
