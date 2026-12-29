import '../../../utils/native_modules/background_timer.dart';
import 'dart:async';
import 'dart:typed_data';
import '../../../utils/java_utf8.dart';
import 'dart:io';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/legacy_error.dart';
import '../../../utils/legacy_string.dart';

import '../../../utils/fs.dart' show gzipString, unGzipString;

export '../../../utils/crypto_utils.dart' show generateRsaKey;

/// 同步服务地址的拆分结果，由 [parseUrl] 生成。
class UrlInfo {
  final String wsProtocol;
  final String httpProtocol;
  final String hostPath;
  final String href;
  const UrlInfo({
    required this.wsProtocol,
    required this.httpProtocol,
    required this.hostPath,
    required this.href,
  });
  Map<String, dynamic> toJson() => {
    'wsProtocol': wsProtocol,
    'httpProtocol': httpProtocol,
    'hostPath': hostPath,
    'href': href,
  };
}

/// 认证后保存的密钥信息 {clientId, key, serverName}，按原始 JSON 包装以便原样存取。
class KeyInfo {
  final dynamic _value;
  const KeyInfo.fromJson(this._value);
  dynamic get clientId => legacyProperty(_value, 'clientId');
  dynamic get key => legacyProperty(_value, 'key');
  dynamic get serverName => legacyProperty(_value, 'serverName');
  dynamic toJson() => _value;
}

// [request] 复刻原 RN fetch（底层 OkHttp 4.9.2）的行为：默认 User-Agent 为 okhttp/4.9.2，最多跟随 20 次重定向，
// Location 不可用时不跟随而直接返回该 3xx 响应；所有 IO 错误和非法 URL 都报为 `TypeError: Network request failed`。
const _okHttpUserAgent = 'okhttp/4.9.2';
const _okHttpMaxFollowUps = 20;

class _TooManyFollowUps implements Exception {
  const _TooManyFollowUps();
}

// 按 OkHttp 的规则求重定向目标；不应跟随时返回 null。
Uri? _okHttpFollowUp(Uri current, HttpClientResponse resp) {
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
  final location = resp.headers.value(HttpHeaders.locationHeader);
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

/// GET [url]，返回响应文本与状态码。[timeout] 单位毫秒，超时抛出 `Exception('Aborted')`。
Future<({String text, int code})> request(
  String url, {
  int timeout = 10000,
  Map<String, String>? headers,
}) async {
  final client = HttpClient()..userAgent = _okHttpUserAgent;
  try {
    return await backgroundDeadline((() async {
      var uri = Uri.parse(url);
      var followUps = 0;
      while (true) {
        final req = await client.getUrl(uri);
        req.followRedirects = false;
        headers?.forEach(req.headers.set);
        final resp = await req.close();
        final next = _okHttpFollowUp(uri, resp);
        if (next != null) {
          await resp.drain<void>();
          if (++followUps > _okHttpMaxFollowUps) throw const _TooManyFollowUps();
          uri = next;
          continue;
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in resp) {
          bytes.add(chunk);
        }
        final text = decodeJavaUtf8(bytes.takeBytes());
        return (text: text, code: resp.statusCode);
      }
    })(), Duration(milliseconds: timeout));
  } on TimeoutException {
    throw Exception('Aborted');
  } on IOException {
    throw LegacyError('Network request failed', name: 'TypeError');
  } on _TooManyFollowUps {
    throw LegacyError('Network request failed', name: 'TypeError');
  } on FormatException {
    throw LegacyError('Network request failed', name: 'TypeError');
  } on ArgumentError {
    throw LegacyError('Network request failed', name: 'TypeError');
  } finally {
    client.close(force: true);
  }
}

/// 编码待发送的消息：超过 1024 个字符时 gzip 后 base64，并加 `cg_` 前缀。
///
/// 名为 encrypt 但并不加密，[keyInfo] 未使用，只为与原接口保持一致。
Future<String> encryptMsg(KeyInfo? keyInfo, String msg) async {
  return msg.length > 1024 ? 'cg_${await gzipString(msg)}' : msg;
}

/// [encryptMsg] 的逆操作：有 `cg_` 前缀时解压，否则原样返回。
Future<String> decryptMsg(KeyInfo? keyInfo, String enMsg) async {
  return enMsg.length >= 3 && enMsg.substring(0, 3) == 'cg_'
      ? unGzipString(enMsg.replaceFirst('cg_', ''))
      : enMsg;
}

class _HostTypeError extends ArgumentError {
  final String description;
  _HostTypeError(this.description);
  @override
  String toString() => description;
}

/// 把服务地址拆成 http/ws 协议与 host 路径，去掉末尾的 `/`；https 对应 wss。
///
/// [href] 不是字符串时抛出与原 JS 实现相同措辞的错误。
UrlInfo parseUrl(dynamic href) {
  if (href is! String) {
    if (legacyNullish(href)) {
      throw _HostTypeError(
        "Cannot read property 'endsWith' of ${legacyString(href)}",
      );
    }
    final method = legacyProperty(href, 'endsWith');
    final name = method is Map || method is List
        ? 'Object'
        : legacyString(method);
    throw _HostTypeError('$name is not a function');
  }
  if (href.endsWith('/')) href = href.replaceFirst(RegExp(r'/$'), '');
  final httpProtocol = RegExp(r'^https:').hasMatch(href) ? 'https:' : 'http:';
  return UrlInfo(
    wsProtocol: httpProtocol == 'https:' ? 'wss:' : 'ws:',
    httpProtocol: httpProtocol,
    hostPath: href.replaceFirst('$httpProtocol//', ''),
    href: href,
  );
}
