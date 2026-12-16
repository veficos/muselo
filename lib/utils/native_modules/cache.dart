import 'package:flutter/services.dart';

const _channel = MethodChannel('com.muselo.app/cache');

Future<int> getAppCacheSize() async {
  try {
    final size = await _channel.invokeMethod<dynamic>('getAppCacheSize');
    if (size is num) return size.truncate();
    return (num.tryParse(size?.toString() ?? '') ?? 0).truncate();
  } on MissingPluginException {
    return 0;
  }
}

Future<void> clearAppCache() async {
  try {
    await _channel.invokeMethod<dynamic>('clearAppCache');
  } on MissingPluginException {
  }
}
