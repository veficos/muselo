import 'dart:collection';
import 'dart:convert';

import '../config/legacy_values.dart' show legacyNumberString;
import 'legacy_undefined.dart';

// 匹配 JSON 字符串字面量或独立的 -0；字符串整体匹配是为了跳过其中的 "-0"。
final _negativeZeroToken = RegExp(
  r'"(?:[^"\\]|\\[\s\S])*"|-0(?=[\x20\t\r\n,\]}]|$)',
);

/// 按 JS `JSON.parse` 的数值语义解码：数字都是 binary64，-0 保持为 -0.0，超出安全整数范围的整数转为 double。
/// 安全范围内的整数仍保留为 Dart int，因为现有的列表下标和原生通道调用依赖它。
dynamic legacyJsonDecode(String source) => jsonDecode(
  source.replaceAllMapped(
    _negativeZeroToken,
    (match) => match[0] == '-0' ? '-0.0' : match[0]!,
  ),
  reviver: (_, value) =>
      value is int && (value > 9007199254740991 || value < -9007199254740991)
      ? value.toDouble()
      : value,
);

// JS 数组下标形式的 key（0 ≤ n < 2^32-1，无前导零）；其他返回 null。
int? _arrayIndex(String key) {
  if (!RegExp(r'^(?:0|[1-9][0-9]{0,9})$').hasMatch(key)) return null;
  final value = int.parse(key);
  return value < 4294967295 ? value : null;
}

/// 按 JS `JSON.stringify` 的规则编码普通的 Map / List 与基本类型。
/// 数字写法、非有限数（写成 null）以及整数 key 排在前面并升序的属性顺序都必须与 JS 一致，
/// 因为备份文件、需要签名的请求体和第三方源请求都能观察到这些差异。
/// undefined 与函数值：在数组中写成 null，在对象中省略。循环引用抛 [JsonCyclicError]。
String legacyJsonEncode(dynamic value) {
  final active = HashSet<Object>.identity();
  final result = StringBuffer();
  void write(dynamic current) {
    if (current is num) {
      result.write(current.isFinite ? legacyNumberString(current) : 'null');
      return;
    }
    if (current == null || current is bool || current is String) {
      result.write(jsonEncode(current));
      return;
    }
    if (current is! List && current is! Map) {
      throw JsonUnsupportedObjectError(current);
    }
    if (!active.add(current as Object)) throw JsonCyclicError(current);
    try {
      if (current is List) {
        result.write('[');
        for (var i = 0; i < current.length; i++) {
          if (i != 0) result.write(',');
          write(
            current[i] is LegacyUndefined || current[i] is Function
                ? null
                : current[i],
          );
        }
        result.write(']');
      } else {
        final map = current as Map;
        if (map.keys.any((key) => key is! String)) {
          throw JsonUnsupportedObjectError(map);
        }
        final indices = <String>[];
        final names = <String>[];
        for (final key in map.keys.cast<String>()) {
          (_arrayIndex(key) == null ? names : indices).add(key);
        }
        indices.sort((a, b) => _arrayIndex(a)!.compareTo(_arrayIndex(b)!));
        result.write('{');
        var first = true;
        for (final key in [...indices, ...names]) {
          if (map[key] is LegacyUndefined || map[key] is Function) continue;
          if (!first) result.write(',');
          first = false;
          result.write(jsonEncode(key));
          result.write(':');
          write(map[key]);
        }
        result.write('}');
      }
    } finally {
      active.remove(current);
    }
  }

  write(value);
  return result.toString();
}
