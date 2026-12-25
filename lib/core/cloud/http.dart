import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'models.dart';

// 网盘 API 的 HTTP 工具。每次请求新建 [HttpClient]，从而跟随应用安装的全局 HttpOverrides（系统代理）。

/// 未指定 User-Agent 时使用的桌面 Chrome UA；部分网盘接口会拒绝非浏览器 UA。
const desktopUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

/// 一次网盘请求的完整响应（正文已全部读入内存）。
class CloudResponse {
  final int status;
  final HttpHeaders headers;
  final List<int> body;
  final List<Cookie> cookies;
  CloudResponse(this.status, this.headers, this.body, this.cookies);

  bool get ok => status >= 200 && status < 300;
  /// 按 UTF-8 解码的正文，非法字节被替换而不报错。
  String get text => utf8.decode(body, allowMalformed: true);

  /// 正文解析为 JSON；不是合法 JSON 时返回 null。
  dynamic get json {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  /// 正文作为 JSON 对象；不是对象时返回空 Map。
  Map<String, dynamic> get map {
    final v = json;
    return v is Map<String, dynamic> ? v : <String, dynamic>{};
  }
}

/// 发送网盘 API 请求并读完整个响应。
///
/// [json]、[form]、[bytes] 三者至多提供一个，前两者会自动设置 Content-Type；[query] 合并进 [url] 的查询参数。
/// 未提供 user-agent 头时使用 [desktopUserAgent]。超时、网络或 TLS 错误统一转成 [CloudException]；
/// 非 2xx 状态不抛异常，由调用方检查 [CloudResponse.ok]。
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
    // 清空 dart:io 的默认 UA，由下方统一设置。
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

/// 编码为 application/x-www-form-urlencoded 正文。
String encodeForm(Map<String, String> form) =>
    form.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&');

/// 构造 multipart/form-data 请求体。[files] 的值为（文件名, 内容），文件名中的双引号会替换为下划线。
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

/// 生成 [bytes] 个安全随机字节的十六进制串。
String randomHex(int bytes) {
  final r = Random.secure();
  return List.generate(bytes, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// 把 `k=v; k2=v2` 形式的 Cookie 串解析成 Map。
Map<String, String> parseCookieHeader(String header) {
  final out = <String, String>{};
  for (final part in header.split(';')) {
    final idx = part.indexOf('=');
    if (idx <= 0) continue;
    out[part.substring(0, idx).trim()] = part.substring(idx + 1).trim();
  }
  return out;
}

/// 把响应中的 Set-Cookie 合并进 Cookie 串：新值覆盖旧值，已过期或值为空的 Cookie 视为删除。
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

/// 把字段读成字符串（数字直接转字符串，避免大整数 id 经 double 转换丢失精度）；null 为空字符串。
String str(dynamic v) => v == null ? '' : '$v';

/// 宽松读取整数：数字取整，字符串尝试解析，失败为 0。
int intOf(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('$v') ?? 0);

/// 按路径依次读取嵌套字段，如 `dig(json, ['data', 'list', 0])`；路径中任一步不存在时返回 null。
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
