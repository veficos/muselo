import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'models.dart';

/// 网盘 API 请求。每次新建 [HttpClient]，跟随应用安装的系统代理（全局 HttpOverrides）。
const desktopUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

class CloudResponse {
  final int status;
  final HttpHeaders headers;
  final List<int> body;
  final List<Cookie> cookies;
  CloudResponse(this.status, this.headers, this.body, this.cookies);

  bool get ok => status >= 200 && status < 300;
  String get text => utf8.decode(body, allowMalformed: true);

  /// 解析 JSON；不是 JSON 时返回 null。
  dynamic get json {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  /// JSON 对象；不是对象时返回空 Map。
  Map<String, dynamic> get map {
    final v = json;
    return v is Map<String, dynamic> ? v : <String, dynamic>{};
  }
}

/// 发送请求。[json]、[form]、[bytes] 三者至多给一个；[query] 会追加到 [url]。
Future<CloudResponse> cloudRequest(
  String method,
  String url, {
  Map<String, String>? query,
  Map<String, String>? headers,
  Object? json,
  Map<String, String>? form,
  List<int>? bytes,
  String? contentType,
  bool followRedirects = true,
  Duration timeout = const Duration(seconds: 30),
}) async {
  var uri = Uri.parse(url);
  if (query != null && query.isNotEmpty) {
    uri = uri.replace(queryParameters: {...uri.queryParametersAll, ...query});
  }
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..userAgent = null;
  try {
    final request = await client.openUrl(method, uri).timeout(timeout);
    request.followRedirects = followRedirects;
    request.maxRedirects = 8;
    var hasUa = false;
    headers?.forEach((k, v) {
      if (k.toLowerCase() == 'user-agent') hasUa = true;
      request.headers.set(k, v, preserveHeaderCase: true);
    });
    if (!hasUa) request.headers.set(HttpHeaders.userAgentHeader, desktopUserAgent);
    List<int>? payload;
    if (json != null) {
      payload = utf8.encode(json is String ? json : jsonEncode(json));
      request.headers.set(HttpHeaders.contentTypeHeader, contentType ?? 'application/json;charset=UTF-8');
    } else if (form != null) {
      payload = utf8.encode(encodeForm(form));
      request.headers.set(HttpHeaders.contentTypeHeader, contentType ?? 'application/x-www-form-urlencoded');
    } else if (bytes != null) {
      payload = bytes;
      if (contentType != null) request.headers.set(HttpHeaders.contentTypeHeader, contentType);
    }
    if (payload != null) {
      request.contentLength = payload.length;
      request.add(payload);
    }
    final response = await request.close().timeout(timeout);
    final body = await response.fold<List<int>>(<int>[], (a, b) => a..addAll(b)).timeout(timeout);
    return CloudResponse(response.statusCode, response.headers, body, response.cookies);
  } on TimeoutException {
    throw const CloudException('timeout');
  } on SocketException catch (e) {
    throw CloudException(e.message);
  } on HandshakeException catch (e) {
    throw CloudException(e.message);
  } finally {
    client.close();
  }
}

String encodeForm(Map<String, String> form) =>
    form.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&');

/// multipart/form-data 请求体。[files] 的值为 (文件名, 内容)。
({List<int> body, String contentType}) buildMultipart(Map<String, String> fields, Map<String, (String, List<int>)> files) {
  final boundary = '----muselo${Random.secure().nextInt(1 << 32).toRadixString(16)}${DateTime.now().microsecondsSinceEpoch}';
  final out = <int>[];
  void line(String s) => out.addAll(utf8.encode('$s\r\n'));
  fields.forEach((k, v) {
    line('--$boundary');
    line('Content-Disposition: form-data; name="$k"');
    line('');
    line(v);
  });
  files.forEach((k, f) {
    line('--$boundary');
    line('Content-Disposition: form-data; name="$k"; filename="${f.$1.replaceAll('"', '_')}"');
    line('Content-Type: application/octet-stream');
    line('');
    out.addAll(f.$2);
    line('');
  });
  line('--$boundary--');
  return (body: out, contentType: 'multipart/form-data; boundary=$boundary');
}

String randomHex(int bytes) {
  final r = Random.secure();
  return List.generate(bytes, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// 'k=v; k2=v2' 形式的 Cookie 串与 Map 互转；[updates] 中的值覆盖原值，空值表示删除。
Map<String, String> parseCookieHeader(String header) {
  final out = <String, String>{};
  for (final part in header.split(';')) {
    final idx = part.indexOf('=');
    if (idx <= 0) continue;
    out[part.substring(0, idx).trim()] = part.substring(idx + 1).trim();
  }
  return out;
}

String mergeCookieHeader(String header, Iterable<Cookie> updates) {
  final map = parseCookieHeader(header);
  for (final c in updates) {
    final expired = c.expires != null && c.expires!.isBefore(DateTime.now()) || c.maxAge == 0;
    if (expired || c.value.isEmpty) {
      map.remove(c.name);
    } else {
      map[c.name] = c.value;
    }
  }
  return map.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

/// 读字符串字段（数字转为字符串，避免大整数 id 精度问题）。
String str(dynamic v) => v == null ? '' : '$v';

int intOf(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);

/// 依次读取嵌套字段，例如 dig(json, ['data', 'list'])。
dynamic dig(dynamic v, List<Object> path) {
  for (final p in path) {
    if (p is String && v is Map) {
      v = v[p];
    } else if (p is int && v is List && p < v.length) {
      v = v[p];
    } else {
      return null;
    }
  }
  return v;
}
