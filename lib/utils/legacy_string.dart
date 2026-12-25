import '../config/legacy_values.dart'
    show legacyNumberString, legacyNumber, legacyPrimitiveEqual;
import 'legacy_undefined.dart';

/// JS `Number(value)` 对普通 JSON 值的转换，数组 / 对象先转成字符串。
num legacyJsonNumber(dynamic value) =>
    legacyNumber(value is List || value is Map ? legacyString(value) : value);

/// JS 宽松相等 `==` 对 JSON 值的语义：null 与 undefined 互等；两个对象只按引用比较；对象与基本类型比较时先转字符串。
bool legacyJsonEqual(dynamic a, dynamic b) {
  if (legacyNullish(a) || legacyNullish(b)) return legacyNullish(a) && legacyNullish(b);
  final aObject = a is Map || a is List;
  final bObject = b is Map || b is List;
  if (aObject && bObject) return identical(a, b);
  return legacyPrimitiveEqual(
    aObject ? legacyString(a) : a,
    bObject ? legacyString(b) : b,
  );
}

/// JS `decodeURIComponent`：非法的 % 转义抛 [FormatException]；原样保留非转义的 Unicode 字符，
/// 解码出的开头 BOM 也保留（垫一个 'x' 防止被吞掉）。
String legacyDecodeURIComponent(String value) {
  if (RegExp(r'%(?![0-9a-fA-F]{2})').hasMatch(value)) {
    throw const FormatException('Malformed URI component');
  }
  return value.replaceAllMapped(RegExp(r'(?:%[0-9a-fA-F]{2})+'), (match) {
    return Uri.decodeComponent('x${match.group(0)}').substring(1);
  });
}

/// JS `String(value)` 对 JSON 值的转换，用于 URL 与表单。不会执行自定义的 toString / valueOf；
/// Map 含 toString 键时按 JS 抛错（无法转换为基本类型）。
String legacyString(dynamic value) {
  if (value == null) return 'null';
  if (value is num) return legacyNumberString(value);
  if (value is List) {
    return value
        .map((item) => legacyNullish(item) ? '' : legacyString(item))
        .join(',');
  }
  if (value is Map) {
    if (value.containsKey('toString')) {
      throw ArgumentError('Cannot convert object to primitive value');
    }
    return '[object Object]';
  }
  return value.toString();
}

/// JS `encodeURIComponent`：孤立的代理码元抛 [FormatException]（对应 JS 的 URIError）。
String legacyEncodeURIComponent(String value) {
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (++i >= value.length) throw const FormatException('URI malformed');
      final low = value.codeUnitAt(i);
      if (low < 0xdc00 || low > 0xdfff) {
        throw const FormatException('URI malformed');
      }
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      throw const FormatException('URI malformed');
    }
  }
  return Uri.encodeComponent(value);
}

final _indexKey = RegExp(r'^(?:0|[1-9][0-9]{0,9})$');
int? _index(String key) {
  if (!_indexKey.hasMatch(key)) return null;
  final value = int.parse(key);
  return value < 4294967295 ? value : null;
}

/// 按原版 `Object.entries(form)` 的顺序编码表单：数组下标形式的 key 升序在前，各 key / value 经 encodeURIComponent。
String legacyFormEncode(Map form) {
  final indexed = <String>[];
  final names = <String>[];
  for (final key in form.keys.cast<String>()) {
    (_index(key) == null ? names : indexed).add(key);
  }
  indexed.sort((a, b) => _index(a)!.compareTo(_index(b)!));
  return [...indexed, ...names]
      .map(
        (key) =>
            '${legacyEncodeURIComponent(key)}=${legacyEncodeURIComponent(legacyString(form[key]))}',
      )
      .join('&');
}
