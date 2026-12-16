import 'native_modules/background_timer.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../config/global_data.dart';
import 'java_utf8.dart';
import 'legacy_json.dart';
import 'legacy_error.dart';
import 'legacy_string.dart';
import 'message.dart';
import 'music_sdk/options.dart';
import 'system_proxy.dart' show systemFindProxy;

const defaultHeaders = {
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36',
};

class RequestOptions {
  String method;
  Map<String, String> headers;
  /// x-www-form-urlencoded 表单
  Map<String, dynamic>? form;
  /// 请求体，Content-Type 为 json 时会被 JSON 序列化；也可以是 String / `List<int>`
  dynamic body;
  /// 返回二进制 body (Uint8List)
  bool binary;
  int timeout;
  /// 对应 fetch cache；no-store / no-cache 为 GET、HEAD 更新 _ 参数。
  Object? cache;

  RequestOptions({
    this.method = 'get',
    Map<String, String>? headers,
    this.form,
    this.body,
    this.binary = false,
    this.timeout = 15000,
    this.cache = 'no-store',
  }) : headers = headers ?? {};
}

class HttpResponse {
  /// 已尝试 JSON 解析；binary 时为 Uint8List
  dynamic body;
  final String rawBody;
  final int statusCode;
  final String statusMessage;
  final String url;
  bool get ok => statusCode >= 200 && statusCode < 300;
  HttpResponse({required this.body, required this.rawBody, required this.statusCode, required this.statusMessage, required this.url});
}

class RequestCancelledException implements Exception {
  final String message;
  RequestCancelledException([this.message = RequestMsg.cancelRequest]);
  @override
  String toString() => message;
}

class RequestObj {
  final Future<HttpResponse> promise;
  final void Function() _abort;
  RequestObj(this.promise, this._abort);
  void cancelHttp() => _abort();
}

/// 所有请求共用一个 HttpClient：连接按主机保活复用，同一音乐平台的后续请求省掉 DNS、TCP 与 TLS 握手。
/// 以前每个请求新建再关闭客户端，每次都要完整握手；iOS 没有 Android 那样的原生 OkHttp 连接池兜底，
/// 蜂窝网络下一次搜索、取链要多等好几个往返。取消单个请求用 [http.AbortableRequest]，不关闭共享客户端。
final _inners = Expando<HttpClient>();

IOClient _newClient() {
  final inner = HttpClient()
    // 共享客户端可能早于 initSystemProxy 创建，直接用会随系统代理变化的选择器（非 Android 恒为直连）。
    ..findProxy = systemFindProxy
    ..connectionTimeout = const Duration(seconds: 10)
    // 比多数服务端的 keep-alive 超时短，减少复用到已被对端关闭的连接。
    ..idleTimeout = const Duration(seconds: 12);
  final client = IOClient(inner);
  _inners[client] = inner;
  return client;
}

IOClient _sharedClient = _newClient();

/// 请求超时或连接层失败时换一个连接池：切换 Wi-Fi / 蜂窝或 NAT 映射过期后，池里的保活连接
/// 可能已经失效却收不到 RST，继续复用会让后面的请求一直挂到超时。旧客户端不强制关闭，进行中的请求照常完成。
void _resetPool(IOClient stale) {
  if (!identical(stale, _sharedClient)) return;
  _sharedClient = _newClient();
  // 不用 IOClient.close()：它会 force 关闭，连带打断同一池里其他进行中的请求。
  _inners[stale]?.close();
}

/// 复用的保活连接已被对端或网络切换断开：请求在收到响应头前失败，幂等请求换新连接重试一次。
bool _isStaleConnection(Object e) {
  if (e is! http.ClientException && e is! SocketException && e is! HttpException) return false;
  final msg = e.toString();
  return msg.contains('Connection closed before full header was received') ||
      msg.contains('Connection reset') ||
      msg.contains('Broken pipe') ||
      msg.contains('Software caused connection abort') ||
      msg.contains('Connection closed while receiving data');
}

/// 连接层失败（非 HTTP 状态码）：换连接池。
bool _isTransportFailure(Object e) =>
    e is TimeoutException || e is SocketException || e is HttpException || e is http.ClientException;

/// 最终响应地址（跟随重定向后的地址）
String _respUrl(http.StreamedResponse r, String url) =>
    r is http.BaseResponseWithUrl ? (r as http.BaseResponseWithUrl).url.toString() : (r.request?.url.toString() ?? url);

final _regx = RegExp(r'(?:\d\w)+');

Future<Map<String, String>> _handleHeaders(String url, RequestOptions options) async {
  final headers = <String, String>{'Accept': 'application/json', ...options.headers};
  if (headers.containsKey(bHh)) {
    var s = utf8.decode(_hexDecode(bHh));
    s = s.replaceFirst(s.substring(s.length - 1), '');
    s = utf8.decode(base64.decode(base64.normalize(s)));
    const appVer = legacyProtocolVersion;
    final v = appVer.split('-')[0].split('.').map((n) => n.length < 3 ? n.padLeft(3, '0') : n).join('');
    final v2 = appVer.split('-').length > 1 ? appVer.split('-')[1] : '';
    final matches = _regx.allMatches('$url$v').map((m) => m.group(0)).toList();
    final jsonStr = const JsonEncoder.withIndent(' ').convert(matches);
    final b64 = base64.encode(utf8.encode(jsonStr + v));
    final deflated = ZLibCodec(raw: true).encode(utf8.encode(b64));
    headers[s] = '${_hexEncode(deflated)}&${int.parse(v)}$v2';
    headers.remove(bHh);
  }
  return {...defaultHeaders, ...headers};
}

List<int> _hexDecode(String hex) {
  final r = <int>[];
  for (var i = 0; i + 1 < hex.length; i += 2) {
    r.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  return r;
}

String _hexEncode(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

String _encodeForm(Map<String, dynamic> form) =>
    legacyFormEncode(form);

String _requestUrl(String url, String method, Object? cache) {
  if ((method != 'GET' && method != 'HEAD') ||
      (cache != 'no-store' && cache != 'no-cache')) {
    return url;
  }
  final parameter = RegExp(r'([?&])_=[^&]*');
  final timestamp = DateTime.now().millisecondsSinceEpoch;
  if (parameter.hasMatch(url)) {
    return url.replaceFirstMapped(parameter, (match) => '${match[1]}_=$timestamp');
  }
  return '$url${url.contains('?') ? '&' : '?'}_=$timestamp';
}

const _okHttpMaxFollowUps = 20;

/// TLS failures and an unusable host are IOExceptions inside OkHttp and reach
/// fetch as "Network request failed"; IOClient only wraps Socket/HttpException.
Future<http.StreamedResponse> _sendTransport(IOClient client, http.BaseRequest req) async {
  try {
    return await client.send(req);
  } on TlsException catch (e) {
    throw http.ClientException(e.toString(), req.url);
  } on ArgumentError catch (e) {
    throw http.ClientException(e.toString(), req.url);
  } on FormatException catch (e) {
    throw http.ClientException(e.message, req.url);
  }
}

Uri? _okHttpFollowUp(Uri current, http.StreamedResponse resp) {
  switch (resp.statusCode) {
    case 300:
    case 301:
    case 302:
    case 303:
    case 307:
    case 308:
      break;
    default:
      return null;
  }
  final location = resp.headers['location'];
  if (location == null) return null;
  final Uri next;
  try {
    next = Uri.parse(current.resolve(location).toString());
  } on FormatException {
    return null;
  }
  if (next.scheme != 'http' && next.scheme != 'https') return null;
  final host = next.host;
  if (host.isEmpty) return null;
  if (InternetAddress.tryParse(host) == null &&
      RegExp(r'[\x00-\x20#%/:?@\[\\\]\x7f]').hasMatch(Uri.decodeComponent(host))) {
    return null;
  }
  return next;
}

RequestObj _fetchData(String url, RequestOptions options) {
  final client = _sharedClient;
  var aborted = false;
  final completer = Completer<HttpResponse>();
  final abortTrigger = Completer<void>();
  Timer? timer;
  http.StreamedResponse? streamed;

  void abort([Object? err]) {
    if (completer.isCompleted) return;
    aborted = true;
    timer?.cancel();
    if (!abortTrigger.isCompleted) abortTrigger.complete();
    completer.completeError(err ?? RequestCancelledException());
  }

  timer = backgroundTimeout(Duration(milliseconds: options.timeout), () {
    _resetPool(client);
    abort(TimeoutException(RequestMsg.timeout));
  });

  () async {
    try {
      final headers = await _handleHeaders(url, options);
      if (aborted) return;
      final method = options.method.toUpperCase();
      final Uri requestUri;
      try {
        requestUri = Uri.parse(_requestUrl(url, method, options.cache));
      } on FormatException catch (e) {
        throw http.ClientException(e.message, null);
      }
      final manualRedirects = method == 'GET' || method == 'HEAD';
      final req = http.AbortableRequest(method, requestUri, abortTrigger: abortTrigger.future);
      req.followRedirects = !manualRedirects;
      dynamic body = options.body;
      if (method == 'POST' || method == 'PUT' || method == 'PATCH') {
        final hasCt = headers.keys.any((k) => k.toLowerCase() == 'content-type');
        if (!hasCt) {
          if (options.form != null) {
            headers['Content-Type'] = 'application/x-www-form-urlencoded';
            body = _encodeForm(options.form!);
          } else {
            headers['Content-Type'] = 'application/json';
          }
        } else if (options.form != null && body == null) {
          body = _encodeForm(options.form!);
        }
      }
      final ct = headers.entries.firstWhere((e) => e.key.toLowerCase() == 'content-type', orElse: () => const MapEntry('', '')).value;
      if (body != null) {
        if (ct.startsWith('application/json') && body is! String && body is! List<int>) {
          body = legacyJsonEncode(body);
        }
        if (body is List<int>) {
          req.bodyBytes = body;
        } else {
          req.bodyBytes = utf8.encode(body.toString());
        }
      }
      req.headers.addAll(headers);
      try {
        streamed = await _sendTransport(client, req);
      } catch (e) {
        if (aborted || !(method == 'GET' || method == 'HEAD') || !_isStaleConnection(e)) rethrow;
        _resetPool(client);
        final retry = http.AbortableRequest(method, requestUri, abortTrigger: abortTrigger.future)
          ..followRedirects = req.followRedirects
          ..headers.addAll(headers);
        streamed = await _sendTransport(_sharedClient, retry);
      }
      if (aborted) return;
      var followUps = 0;
      while (manualRedirects) {
        final next = _okHttpFollowUp(streamed!.request?.url ?? requestUri, streamed!);
        if (next == null) break;
        await streamed!.stream.drain<void>();
        if (aborted) return;
        if (++followUps > _okHttpMaxFollowUps) {
          throw http.ClientException('Too many follow-up requests: $followUps', next);
        }
        final follow = http.AbortableRequest(method, next, abortTrigger: abortTrigger.future)
          ..followRedirects = false
          ..headers.addAll(headers);
        streamed = await _sendTransport(client, follow);
        if (aborted) return;
      }
      final bytes = await streamed!.stream.toBytes();
      if (aborted) return;
      timer?.cancel();
      if (options.binary) {
        completer.complete(HttpResponse(
          body: Uint8List.fromList(bytes),
          rawBody: '',
          statusCode: streamed!.statusCode,
          statusMessage: streamed!.reasonPhrase ?? '',
          url: _respUrl(streamed!, url),
        ));
        return;
      }
      final text = decodeJavaUtf8(bytes);
      dynamic parsed = text;
      try {
        parsed = legacyJsonDecode(text);
      } catch (_) {}
      completer.complete(HttpResponse(
        body: parsed,
        rawBody: text,
        statusCode: streamed!.statusCode,
        statusMessage: streamed!.reasonPhrase ?? '',
        url: _respUrl(streamed!, url),
      ));
    } catch (e) {
      timer?.cancel();
      if (!aborted && _isTransportFailure(e)) _resetPool(client);
      if (!completer.isCompleted) completer.completeError(e);
    }
  }();

  return RequestObj(completer.future, () => abort());
}

/// 发起请求，并把超时/取消、网络等底层错误转换为 [RequestMsg] 提示（不重试）。
RequestObj httpFetch(String url, [RequestOptions? options]) {
  final requestObj = _fetchData(url, options ?? RequestOptions());
  final promise = requestObj.promise.catchError((Object err) {
    if (err is TimeoutException || err is RequestCancelledException) {
      throw Exception(RequestMsg.timeout);
    }
    if (err is SocketException) throw Exception(RequestMsg.notConnectNetwork);
    if (err is http.ClientException) throw LegacyError(RequestMsg.notConnectNetwork);
    if (err is HttpException) throw Exception(RequestMsg.unachievable);
    throw err;
  });
  return RequestObj(promise, requestObj.cancelHttp);
}

Future<void> checkUrl(String url, [RequestOptions? options]) async {
  final opts = options ?? RequestOptions();
  opts.method = 'head';
  final resp = await _fetchData(url, opts).promise;
  if (resp.statusCode != 200) throw Exception('${resp.statusCode}');
}
