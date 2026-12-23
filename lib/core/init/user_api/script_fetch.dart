import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;


import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../utils/legacy_string.dart';
import '../../../utils/legacy_undefined.dart';

const scriptUserAgent = 'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36';

class ScriptFetchError implements Exception {
  const ScriptFetchError(this.message);
  final String message;
  @override String toString() => message;
}

class ScriptAbortSignal {
  bool aborted = false;
  final _listeners = <void Function()>[];
  void add(void Function() listener) => _listeners.add(listener);
  void remove(void Function() listener) => _listeners.remove(listener);
  void abort() {
    if (aborted) return;
    aborted = true;
    for (final listener in List<void Function()>.of(_listeners)) { listener(); }
  }
}

class ScriptFetchResponse {
  ScriptFetchResponse({required this.headers, required this.status,
    required this.statusText, required this.url, required this.text, required this.base64});
  final Map<String, dynamic> headers;
  final int status;
  final String statusText;
  final String url;
  final Future<String> Function() text;
  final Future<String> Function() base64;
  bool get ok => status >= 200 && status < 300;
}

typedef ScriptFetch = Future<ScriptFetchResponse> Function(
    dynamic url, Map<String, dynamic> options, ScriptAbortSignal signal);

/// whatwg-fetch Request + RN XMLHttpRequest's JSON input boundary. The original
/// headers object is sent again by fetch, so differently cased names overwrite
/// at setRequestHeader instead of sending the Headers constructor's merged value.
class ScriptFetchPlan {
  ScriptFetchPlan(dynamic input, Map<String, dynamic> options, {int? now}) {
    url = legacyString(input);
    final raw = Map<String, dynamic>.from(options['headers'] as Map);
    final merged = <String, String>{};
    final validName = RegExp(r"^[a-zA-Z0-9\-#$%&'*+.^_`|~!]+$");
    for (final e in raw.entries) {
      if (!validName.hasMatch(e.key)) {
        throw ScriptFetchError('Invalid character in header field name: "${e.key}"');
      }
      final name = e.key.toLowerCase(), value = legacyString(e.value);
      final old = merged[name];
      merged[name] = old != null && old.isNotEmpty ? '$old, $value' : value;
      headers[name] = value;
    }
    final requested = legacyTruthy(options['method']) ? options['method'] as String : 'GET';
    method = requested.toUpperCase();
    final body = legacyProperty(options, 'body');
    if ((method == 'GET' || method == 'HEAD') && legacyTruthy(body)) {
      throw const ScriptFetchError('Body not allowed for GET or HEAD requests');
    }
    String? inferred;
    if (body is String || legacyTruthy(body)) {
      inferred = 'text/plain;charset=UTF-8';
    }
    if ((merged['content-type'] ?? '').isEmpty && inferred != null && !headers.containsKey('content-type')) {
      headers['content-type'] = inferred;
    }
    data = {
      if (body is String) 'string': body
      else ...legacySongCopy(body),
      'trackingName': 'unknown',
    };
    if (legacyTruthy(data['formData'])) {
      data['formData'] = (data['formData'] as List).map((dynamic item) {
        final part = Map<String, dynamic>.from(item as Map);
        part['headers'] = [for (final e in legacySongCopy(part['headers']).entries) [e.key, e.value]];
        return part;
      }).toList();
    }
    credentials = options['credentials'] != 'omit';
    if ((method == 'GET' || method == 'HEAD') &&
        (options['cache'] == 'no-store' || options['cache'] == 'no-cache')) {
      final stamp = now ?? DateTime.now().millisecondsSinceEpoch;
      final pattern = RegExp(r'([?&])_=[^&]*');
      if (pattern.hasMatch(url)) {
        url = url.replaceFirstMapped(pattern, (m) => '${m[1]}_=$stamp');
      } else {
        url += '${url.contains('?') ? '&' : '?'}_=$stamp';
      }
    }
    if (url.isEmpty) throw const ScriptFetchError('Cannot load an empty url');
  }
  late final String method;
  late String url;
  final headers = <String, String>{};
  late final Map<String, dynamic> data;
  late final bool credentials;
}

/// 与 request.dart 的 maxScriptTextBodyBytes 相同（避免循环导入单独声明）。
const maxFallbackTextBodyBytes = 8 * 1024 * 1024;

Future<ScriptFetchResponse> scriptFetch(dynamic url, Map<String, dynamic> options, ScriptAbortSignal signal) =>
    _fallback(url, options, signal);

/// 音源脚本的请求共用一个 HttpClient，按主机保活复用连接。
/// 以前每个请求新建客户端，脚本取一次链接常要连发几次请求，每次都重做 DNS、TCP 与 TLS 握手。
HttpClient _newFallbackClient() => HttpClient()
  ..connectionTimeout = const Duration(seconds: 10)
  ..idleTimeout = const Duration(seconds: 12);

HttpClient _fallbackClient = _newFallbackClient();

/// 连接层失败时换连接池（网络切换后旧的保活连接可能已失效又收不到 RST）；旧池不强制关闭。
void _resetFallbackPool(HttpClient stale) {
  if (!identical(stale, _fallbackClient)) return;
  _fallbackClient = _newFallbackClient();
  stale.close();
}

/// 复用到已断开的保活连接：收到响应头前就失败，GET 换新连接重试一次。
bool _isStaleConnection(Object e) {
  final msg = e.toString();
  return msg.contains('Connection closed before full header was received') ||
      msg.contains('Connection reset') ||
      msg.contains('Broken pipe') ||
      msg.contains('Software caused connection abort');
}

Future<ScriptFetchResponse> _fallback(dynamic url, Map<String, dynamic> options, ScriptAbortSignal signal) async {
  final plan = ScriptFetchPlan(url, options);
  if (signal.aborted) throw const ScriptFetchError('Aborted');
  var client = _fallbackClient;
  var retried = false;
  final result = Completer<ScriptFetchResponse>();
  HttpClientRequest? pending;
  var aborted = false;
  var drained = false;
  void abort() {
    if (result.isCompleted) return;
    aborted = true;
    // 先完成再中止：abort 会让挂起的 await 失败，catch 分支可能先 completeError，
    // 之后再 complete 会抛 "Future already completed"。只中止这个请求，共享客户端不关。
    result.completeError(const ScriptFetchError('Aborted'));
    pending?.abort();
  }
  signal.add(abort);
  // 音源脚本 GET 歌曲文件探测链接时，不能把整首歌读进内存再转成字符串：文本请求遇到音视频类型
  // 或超过上限的正文时不再下载，正文为空，与 request.dart 的 skipScriptTextBody 对脚本的结果一致。
  final wantsBinary = legacyTruthy(options['binary']);
  () async {
    try {
      Future<HttpClientResponse> send() async {
        final request = pending = await client.openUrl(plan.method, Uri.parse(plan.url));
        if (aborted) {
          request.abort();
          throw const ScriptFetchError('Aborted');
        }
        plan.headers.forEach(request.headers.set);
        if (plan.data['string'] is String) request.add(utf8.encode(plan.data['string'] as String));
        return request.close();
      }

      HttpClientResponse response;
      try {
        response = await send();
      } catch (e) {
        if (aborted || retried || plan.method.toUpperCase() != 'GET' || !_isStaleConnection(e)) rethrow;
        retried = true;
        _resetFallbackPool(client);
        client = _fallbackClient;
        response = await send();
      }
      final headers = <String, dynamic>{};
      response.headers.forEach((k, v) => headers[k] = v.join(', '));
      final type = (response.headers.contentType?.mimeType ?? '').toLowerCase();
      final skipBody = !wantsBinary && (type.startsWith('audio/') || type.startsWith('video/') ||
          response.contentLength > maxFallbackTextBodyBytes);
      final builder = BytesBuilder(copy: false);
      if (!skipBody) {
        var truncated = false;
        await for (final chunk in response) {
          builder.add(chunk);
          if (!wantsBinary && builder.length > maxFallbackTextBodyBytes) {
            builder.clear();
            truncated = true;
            break;
          }
        }
        drained = !truncated;
      }
      if (result.isCompleted) return;
      final bytes = builder.takeBytes();
      var finalUrl = plan.url;
      if (response.redirects.isNotEmpty) {
        finalUrl = Uri.parse(plan.url).resolveUri(response.redirects.last.location).toString();
      }
      result.complete(ScriptFetchResponse(headers: headers, status: response.statusCode,
        statusText: '', url: finalUrl,
        text: () async => utf8.decode(bytes, allowMalformed: true),
        base64: () async => base64Encode(bytes)));
    } catch (_) {
      if (!aborted) _resetFallbackPool(client);
      if (!result.isCompleted) result.completeError(const ScriptFetchError('Network request failed'));
    } finally {
      signal.remove(abort);
      // 没读完的响应（跳过正文、超过上限）要中止，否则这条连接既不能复用也不会释放。
      if (!drained) pending?.abort();
    }
  }();
  return result.future;
}
