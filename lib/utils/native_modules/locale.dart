import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('com.muselo.app/locale');

/// 按用户语言的排序规则（Android 平台 ICU collation，而非 UTF-16 顺序）对 [values] 排序，返回排序后的原下标。
/// [locale] 缺省时用系统语言。
Future<List<int>> sortOrder(
  List<String?> values, {
  String? locale,
  bool descending = false,
}) async {
  if (!Platform.isAndroid) return _dartSortOrder(values, descending);
  return ((await _channel.invokeMethod<List>('sort', {
  'values': values,
  'locale': locale?.replaceAll('_', '-'),
  'descending': descending,
}))!).cast<int>();
}

// 非 Android 没有 ICU 通道：按 UTF-16 顺序稳定排序，null 在最前；降序只反转比较结果，相等项保持原顺序。
List<int> _dartSortOrder(List<String?> values, bool descending) {
  final order = List<int>.generate(values.length, (i) => i);
  int cmp(int a, int b) {
    final x = values[a], y = values[b];
    final c = x == null ? (y == null ? 0 : -1) : (y == null ? 1 : x.compareTo(y));
    if (c != 0) return descending ? -c : c;
    return a.compareTo(b);
  }
  order.sort(cmp);
  return order;
}
