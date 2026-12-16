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

/// Muselo.Sync.UrlInfo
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

/// Muselo.Sync.KeyInfo
class KeyInfo {
  final dynamic _value;
  const KeyInfo.fromJson(this._value);
  dynamic get clientId => legacyProperty(_value, 'clientId');
  dynamic get key => legacyProperty(_value, 'key');
  dynamic get serverName => legacyProperty(_value, 'serverName');
  dynamic toJson() => _value;
}

/// 对应 fetch -> {text, code}
///
/// Original fetch runs on RN NetworkingModule/OkHttp 4.9.2: default
/// `User-Agent: okhttp/4.9.2`, up to 20 follow-ups, an unusable Location is
/// not followed (the 3xx response itself is returned), and every IOException
/// or invalid request URL reaches whatwg-fetch as
/// `TypeError: Network request failed`.
const _okHttpUserAgent = 'okhttp/4.9.2';
const _okHttpMaxFollowUps = 20;

class _TooManyFollowUps implements Exception {
  const _TooManyFollowUps();
}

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

/// 消息长度超过 1024 时使用 gzip + base64，并加 'cg_' 前缀
Future<String> encryptMsg(KeyInfo? keyInfo, String msg) async {
  return msg.length > 1024 ? 'cg_${await gzipString(msg)}' : msg;
}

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
