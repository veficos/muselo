import 'dart:io';

import 'package:flutter/services.dart';

// 让 Dart 的 HttpClient 遵循 Android 系统代理（Dart 默认不读系统代理）。配置来自原生端的 Java 系统属性
// http(s).proxyHost / proxyPort / nonProxyHosts。

const _channel = MethodChannel('com.muselo.app/systemProxy');

class _ProxyConfig {
  final String? host;
  final int? port;
  final List<RegExp> bypass;
  const _ProxyConfig(this.host, this.port, this.bypass);
}

_ProxyConfig _http = const _ProxyConfig(null, null, []);
_ProxyConfig _https = const _ProxyConfig(null, null, []);

// 按 Java 的 nonProxyHosts 规则生成直连列表：默认包含本机地址，`|` 分隔，支持首尾 `*` 通配；
// 显式设为空串时不直连任何主机。
List<RegExp> _bypass(String? value) {
  if (value == '') return [];
  return [
    for (final part in ['localhost', '127.*', '[::1]', '0.0.0.0', '[::0]', ...?value?.split('|')])
      if (part.isNotEmpty)
        RegExp('^(?:${part.startsWith('*') ? '.*${RegExp.escape(part.substring(1))}' : part.endsWith('*') ? '${RegExp.escape(part.substring(0, part.length - 1))}.*' : RegExp.escape(part)})\$', caseSensitive: false),
  ];
}

_ProxyConfig _parse(Map? m, String scheme) {
  final host = m?['$scheme.proxyHost'] as String?;
  final port = int.tryParse((m?['$scheme.proxyPort'] as String?) ?? '') ?? (scheme == 'https' ? 443 : 80);
  if (host == null || host.isEmpty) return const _ProxyConfig(null, null, []);
  return _ProxyConfig(host, port, _bypass(m?['$scheme.nonProxyHosts'] as String?));
}

void _apply(Map? m) {
  _http = _parse(m, 'http');
  _https = _parse(m, 'https');
}

/// HttpClient.findProxy 回调，选择结果与 Java ProxySelector.getDefault().select(uri) 一致：返回 'DIRECT' 或 'PROXY host:port'。
String systemFindProxy(Uri uri) {
  final config = uri.scheme == 'https' || uri.scheme == 'wss' ? _https : _http;
  final host = config.host;
  if (host == null) return 'DIRECT';
  // 应用自己的本地回环服务（播放缓存、网盘中转）永远直连：即使系统代理的排除列表为空也不能走代理。
  final ip = InternetAddress.tryParse(uri.host);
  if (uri.host == 'localhost' || (ip != null && ip.isLoopback)) return 'DIRECT';
  final destination = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
  if (config.bypass.any((r) => r.hasMatch(destination))) return 'DIRECT';
  return 'PROXY $host:${config.port}';
}

// 让之后创建的所有 HttpClient（包括第三方包的）都使用系统代理选择。
class _SystemProxyOverrides extends HttpOverrides {
  final HttpOverrides? previous;
  _SystemProxyOverrides(this.previous);
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      (previous?.createHttpClient(context) ?? super.createHttpClient(context))
        ..findProxy = systemFindProxy;
}

/// 读取当前系统代理，并跟随 Proxy.PROXY_CHANGE_ACTION 广播更新（仅 Android；原生通道缺失时不启用）。
Future<void> initSystemProxy() async {
  if (!Platform.isAndroid) return;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'changed') _apply(call.arguments as Map?);
  });
  try {
    _apply(await _channel.invokeMethod<Map>('get'));
  } on MissingPluginException {
    return;
  }
  HttpOverrides.global = _SystemProxyOverrides(HttpOverrides.current);
}
