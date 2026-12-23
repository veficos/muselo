import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('com.muselo.app/locale');

/// Platform ICU collation, matching the user's language rather than UTF-16 order.
Future<List<int>> sortOrder(
  List<String?> values, {
  String? locale,
  bool descending = false,
  bool preserveCodeUnits = false,
}) async {
  if (!Platform.isAndroid) return _dartSortOrder(values, descending);
  return ((await _channel.invokeMethod<List>('sort', {
  if (preserveCodeUnits)
    'codeUnits': values.map((value) => value?.codeUnits).toList()
  else
    'values': values,
  'locale': locale?.replaceAll('_', '-'),
  'descending': descending,
}))!).cast<int>();
}

/// 非 Android 没有 ICU 通道：按 UTF-16 顺序稳定排序，null 在最前；降序只反转比较结果，相等项保持原顺序。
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
