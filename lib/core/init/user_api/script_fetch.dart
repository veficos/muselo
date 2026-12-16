import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/services.dart';

import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../utils/legacy_string.dart';
import '../../../utils/legacy_undefined.dart';
import 'script_blob.dart';
import 'script_reader_error.dart';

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
    required this.statusText, required this.url, required this.text, required this.base64, this.nativeBlob, void Function()? releaseRequestBody})
      : _releaseRequestBody = releaseRequestBody;
  final ScriptBlob? nativeBlob;
  final void Function()? _releaseRequestBody;
  void releaseRequestBody() => _releaseRequestBody?.call();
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
    if (body is ScriptBlob) {
      if (legacyTruthy(body.type)) inferred = legacyString(body.type);
    } else if (body is String || legacyTruthy(body)) {
      inferred = 'text/plain;charset=UTF-8';
    }
    if ((merged['content-type'] ?? '').isEmpty && inferred != null && !headers.containsKey('content-type')) {
      headers['content-type'] = inferred;
    }
    data = {
      if (body is String) 'string': body
      else if (body is ScriptBlob) 'blob': body.nativeData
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

class _ResponseBlobOwner {
  _ResponseBlobOwner(this.blob);
  final ScriptBlob blob;
  int _reads = 0;
  bool _releaseRequested = false, _closed = false;
  Future<String> read(Future<String> Function() action) async {
    _reads++;
    try { return await action(); } finally { _reads--; _releaseIfReady(); }
  }
  void release() { _releaseRequested = true; _releaseIfReady(); }
  void _releaseIfReady() {
    if (!_releaseRequested || _reads != 0 || _closed) return;
    _closed = true;
    blob.close();
  }
}

class _Pending {
  final result = Completer<ScriptFetchResponse>();
  int status = 0;
  String url = '';
  late String initialUrl;
  ScriptBlob? body;
  void releaseBody() { final owned = body; body = null; owned?.close(); }
  Map<String, dynamic> headers = {};
  late void Function() detach;
}

/// Runs the original Networking/Blob/FileReader path. Responses retain native
/// Blob metadata until read.
class NativeScriptFetch {
  NativeScriptFetch({BinaryMessenger? messenger, this.requestOwnsResponseBody = false})
      : _channel = MethodChannel('com.muselo.app/scriptNetworking', const StandardMethodCodec(), messenger),
        _events = EventChannel('com.muselo.app/scriptNetworking_event', const StandardMethodCodec(), messenger),
        blobs = ScriptBlobManager(messenger: messenger);
  final bool requestOwnsResponseBody;
  final ScriptBlobManager blobs;
  final MethodChannel _channel;
  final EventChannel _events;
  StreamSubscription<dynamic>? _subscription;
  final _pending = <int, _Pending>{};
  int _nextId = 1;

  void _listen() {
    _subscription ??= _events.receiveBroadcastStream().listen((dynamic event) {
      if (event is! Map || event['data'] is! List) return;
      final args = event['data'] as List;
      if (args.isEmpty) return;
      final p = _pending[args[0]];
      if (p == null) {
        if (event['name'] == 'didReceiveNetworkData') {
          blobs.fromOptions(Map<String, dynamic>.from(args[1] as Map)).close();
        }
        return;
      }
      switch (event['name']) {
        case 'didReceiveNetworkResponse':
          p.status = (args[1] as num).toInt();
          p.headers = _responseHeaders(Map<String, dynamic>.from(args[2] as Map));
          p.url = args[3] as String;
        case 'didReceiveNetworkData':
          p.releaseBody();
          p.body = blobs.fromOptions(Map<String, dynamic>.from(args[1] as Map));
        case 'didCompleteNetworkResponse':
          _pending.remove(args[0]);
          p.detach();
          Timer.run(() {
            if (args[1] != null) {
              p.releaseBody();
              p.result.completeError(ScriptFetchError(args.length > 2 && args[2] == true
                  ? 'Network request timed out' : 'Network request failed'));
            } else {
              final status = p.initialUrl.startsWith('file://') && (p.status < 200 || p.status > 599) ? 200 : p.status;
              if (status < 200 || status > 599) {
                p.releaseBody();
                throw const ScriptFetchError("Failed to construct 'Response': The status provided (0) is outside the range [200, 599].");
              }
              final blob = p.body ?? blobs.createFromParts([]);
              p.body = null;
              final owner = _ResponseBlobOwner(blob);
              if (!legacyTruthy(p.headers['content-type']) && legacyTruthy(blob.type)) {
                p.headers['content-type'] = legacyString(blob.type);
              }
              final encoding = RegExp(r'charset=([A-Za-z0-9_-]+)').firstMatch(legacyString(blob.type))?.group(1) ?? 'utf-8';
              p.result.complete(ScriptFetchResponse(
                headers: p.headers, status: status, statusText: '', url: p.url,
                nativeBlob: blob,
                text: () => owner.read(() => blob.readAsText(encoding)),
                base64: () => owner.read(() => readScriptBlobAsBase64(blob)),
                releaseRequestBody: requestOwnsResponseBody ? owner.release : null,
              ));
            }
          });
      }
    });
  }

  Future<ScriptFetchResponse> fetch(dynamic url, Map<String, dynamic> options, ScriptAbortSignal signal) async {
    final plan = ScriptFetchPlan(url, options);
    if (signal.aborted) throw const ScriptFetchError('Aborted');
    _listen();
    final id = _nextId++, p = _Pending()..initialUrl = plan.url;
    void abort() {
      if (_pending.remove(id) == null) return;
      p.detach();
      p.releaseBody();
      unawaited(_channel.invokeMethod<void>('abortRequest', [id]));
      Timer.run(() => p.result.completeError(const ScriptFetchError('Aborted')));
    }
    p.detach = () => signal.remove(abort);
    signal.add(abort);
    _pending[id] = p;
    unawaited(_channel.invokeMethod<void>('sendRequest', [
      plan.method, plan.url, id,
      [for (final e in plan.headers.entries) [e.key, e.value]],
      plan.data, 'blob', true, 0, plan.credentials,
    ]).catchError((Object error, StackTrace stack) {
      if (_pending.remove(id) == null) return;
      p.detach();
      p.releaseBody();
      p.result.completeError(error, stack);
    }));
    return p.result.future;
  }
}

Map<String, dynamic> _responseHeaders(Map<String, dynamic> raw) {
  final headers = <String, dynamic>{};
  for (final e in raw.entries) {
    final name = e.key.toLowerCase();
    final value = legacyString(e.value).trim();
    headers[name] = headers.containsKey(name) ? '${headers[name]}, $value' : value;
  }
  final keys = headers.keys.toList()..sort((a, b) => a.toUpperCase().compareTo(b.toUpperCase()));
  return {for (final key in keys) key: headers[key]};
}

/// 与 request.dart 的 maxScriptTextBodyBytes 相同（避免循环导入单独声明）。
const maxFallbackTextBodyBytes = 8 * 1024 * 1024;

final _native = NativeScriptFetch(requestOwnsResponseBody: true);
Future<ScriptFetchResponse> scriptFetch(dynamic url, Map<String, dynamic> options, ScriptAbortSignal signal) =>
    Platform.isAndroid ? _native.fetch(url, options, signal) : _fallback(url, options, signal);

/// iOS 上音源脚本的请求共用一个 HttpClient，按主机保活复用连接（Android 走原生 OkHttp 连接池）。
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
  // 非 Android（iOS）没有原生 Blob 网络层：音源脚本 GET 歌曲文件探测链接时，旧实现会把整首
  // 歌读进 List<int> 再转成字符串发给脚本，慢且占内存，取链迟迟不返回。文本请求遇到音视频类型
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
