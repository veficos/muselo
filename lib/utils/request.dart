import 'native_modules/background_timer.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'java_utf8.dart';
import 'legacy_json.dart';
import 'legacy_error.dart';
import 'legacy_string.dart';
import 'message.dart';
import 'system_proxy.dart' show systemFindProxy;

// HTTP 请求层：行为对齐原版 RN fetch（Android OkHttp）的语义，包括手动跟随重定向、UTF-8 解码与 JSON 自动解析。

/// 每个请求默认附带的请求头。
const defaultHeaders = {
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0.3497.100 Safari/537.36',
};

/// 请求参数。
class RequestOptions {
  String method;
  Map<String, String> headers;
  /// x-www-form-urlencoded 表单；没有指定 Content-Type 时用它作为请求体。
  Map<String, dynamic>? form;
  /// 请求体：Content-Type 为 JSON 且不是 String / `List<int>` 时按 JS 规则 JSON 序列化。
  dynamic body;
  /// 为 true 时 body 返回原始字节（Uint8List），不解码。
  bool binary;

  /// 整个请求（含读取响应体）的超时，毫秒。
  int timeout;
  /// 对应 fetch 的 cache 选项；为 no-store / no-cache 时给 GET、HEAD 请求加上或刷新时间戳参数 `_`。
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

/// 响应。
class HttpResponse {
  /// 响应体：能解析为 JSON 时为解析结果，否则为文本；binary 请求时为 Uint8List。
  dynamic body;
  /// 解码后的原始文本；binary 请求时为空串。
  final String rawBody;
  final int statusCode;
  final String statusMessage;
  /// 跟随重定向后的最终地址。
  final String url;
  bool get ok => statusCode >= 200 && statusCode < 300;
  HttpResponse({required this.body, required this.rawBody, required this.statusCode, required this.statusMessage, required this.url});
}

/// 请求被主动取消。
class RequestCancelledException implements Exception {
  final String message;
  RequestCancelledException([this.message = RequestMsg.cancelRequest]);
  @override
  String toString() => message;
}

/// 进行中的请求：[promise] 为结果，[cancelHttp] 取消请求。
class RequestObj {
  final Future<HttpResponse> promise;
  final void Function() _abort;
  RequestObj(this.promise, this._abort);
  void cancelHttp() => _abort();
}

// 所有请求共用一个 HttpClient：连接按主机保活复用，同一音乐平台的后续请求省掉 DNS、TCP 与 TLS 握手。
// 以前每个请求新建再关闭客户端，每次都要完整握手；iOS 又没有 Android 那样的原生 OkHttp 连接池兜底，
// 蜂窝网络下一次搜索、取链接要多等好几个往返。取消单个请求用 http.AbortableRequest，不关闭共享客户端。
// 这里记录 IOClient 对应的底层 HttpClient，以便不强制地关闭它。
final _inners = Expando<HttpClient>();

IOClient _newClient() {
  final inner = HttpClient()
    // 共享客户端可能早于 initSystemProxy 创建，所以直接挂会随系统代理变化的选择器（非 Android 恒为直连）。
    ..findProxy = systemFindProxy
    ..connectionTimeout = const Duration(seconds: 10)
    // 比多数服务端的 keep-alive 超时短，减少复用到已被对端关闭的连接。
    ..idleTimeout = const Duration(seconds: 12);
  final client = IOClient(inner);
  _inners[client] = inner;
  return client;
}

IOClient _sharedClient = _newClient();

// 请求超时或连接层失败时换一个连接池：切换 Wi-Fi / 蜂窝或 NAT 映射过期后，池里的保活连接
// 可能已经失效却收不到 RST，继续复用会让后面的请求一直挂到超时。旧客户端不强制关闭，进行中的请求照常完成。
// 只有 [stale] 仍是当前共享客户端时才替换，避免并发失败时重复重建。
void _resetPool(IOClient stale) {
  if (!identical(stale, _sharedClient)) return;
  _sharedClient = _newClient();
  // 不用 IOClient.close()：它会强制关闭，连带打断同一池里其他进行中的请求。
  _inners[stale]?.close();
}

// 判断是否为复用的保活连接已被对端或网络切换断开（收到响应头前失败）；这类失败对幂等请求换新连接重试一次。
bool _isStaleConnection(Object e) {
  if (e is! http.ClientException && e is! SocketException && e is! HttpException) return false;
  final msg = e.toString();
  return msg.contains('Connection closed before full header was received') ||
      msg.contains('Connection reset') ||
      msg.contains('Broken pipe') ||
      msg.contains('Software caused connection abort') ||
      msg.contains('Connection closed while receiving data');
}

// 连接层失败（而非 HTTP 状态码错误），需要换连接池。
bool _isTransportFailure(Object e) =>
    e is TimeoutException || e is SocketException || e is HttpException || e is http.ClientException;

// 最终响应地址（跟随重定向之后）。
String _respUrl(http.StreamedResponse r, String url) =>
    r is http.BaseResponseWithUrl ? (r as http.BaseResponseWithUrl).url.toString() : (r.request?.url.toString() ?? url);

Future<Map<String, String>> _handleHeaders(String url, RequestOptions options) async {
  final headers = <String, String>{'Accept': 'application/json', ...options.headers};
  return {...defaultHeaders, ...headers};
}


String _encodeForm(Map<String, dynamic> form) =>
    legacyFormEncode(form);

// 按 fetch 的 cache 语义给 GET / HEAD 加时间戳参数 `_` 防缓存；已有 `_` 参数时更新其值。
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

// 与 OkHttp 相同的最大重定向次数。
const _okHttpMaxFollowUps = 20;

// 在 OkHttp 中，TLS 失败和不可用的主机都是 IOException，到 fetch 层统一表现为 "Network request failed"；
// 而 IOClient 只包装 Socket / HttpException，所以这里把其余几类也转成 ClientException。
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

// 按 OkHttp 的规则计算重定向目标：只处理 3xx 中的 300/301/302/303/307/308，目标必须是 http(s) 且主机名合法；
// 不跟随时返回 null。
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

// 请求主流程：超时计时器覆盖整个请求（含读取响应体），超时会重建连接池。
// GET / HEAD 手动跟随重定向（OkHttp 语义），其他方法交给 HttpClient；GET / HEAD 遇到失效连接时换新连接重试一次。
// 文本响应按 Java 的 UTF-8 规则解码并尝试 JSON 解析，失败则保留文本。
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

/// 发起请求，并把底层错误转换为 [RequestMsg] 文案：超时与取消都报「请求超时」，网络层失败报「无法连接到服务器」，
/// HTTP 协议错误报「接口无法访问」。除失效连接的一次自动重连外不重试。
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

/// 用 HEAD 请求检查地址是否可访问；状态码不是 200 时抛出包含状态码的异常。注意会修改 [options] 的 method。
Future<void> checkUrl(String url, [RequestOptions? options]) async {
  final opts = options ?? RequestOptions();
  opts.method = 'head';
  final resp = await _fetchData(url, opts).promise;
  if (resp.statusCode != 200) throw Exception('${resp.statusCode}');
}
