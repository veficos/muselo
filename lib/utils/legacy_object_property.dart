import 'legacy_undefined.dart';
import 'legacy_map.dart' show legacySameValueZero;
import 'legacy_string.dart' show legacyString;

/// 模拟 JS `Object.entries`：数组下标形式的 key 升序排在前，其余按插入顺序；列表与字符串按下标展开
/// （字符串按 UTF-16 码元）。null / undefined 抛 [ArgumentError]。
List<MapEntry<String, dynamic>> legacyObjectEntries(dynamic value) {
  if (legacyNullish(value))
    throw ArgumentError('Cannot convert nullish object');
  final values = value is Map
      ? value
      : value is List || value is String
      ? {for (var i = 0; i < value.length; i++) '$i': value[i]}
      : <String, dynamic>{};
  final indexed = <MapEntry<String, dynamic>>[],
      other = <MapEntry<String, dynamic>>[];
  for (final key in values.keys.cast<String>()) {
    final n = int.tryParse(key);
    final target = n != null && n >= 0 && n < 4294967295 && '$n' == key
        ? indexed
        : other;
    target.add(MapEntry(key, legacyProperty(values, key)));
  }
  indexed.sort((a, b) => int.parse(a.key).compareTo(int.parse(b.key)));
  return [...indexed, ...other];
}

/// 模拟 JS `for...of` 的可迭代约定：列表直接迭代，字符串按码位迭代，其他值抛 [ArgumentError]。
Iterable<dynamic> legacyIterable(dynamic value) {
  if (value is List) return value;
  if (value is String) return value.runes.map(String.fromCharCode);
  throw ArgumentError('Value is not iterable');
}

/// JS 的严格相等 `===`：NaN 不等于自身，对象按引用比较。
bool legacyStrictEqual(dynamic a, dynamic b) {
  if (a is LegacyUndefined || b is LegacyUndefined)
    return a is LegacyUndefined && b is LegacyUndefined;
  if (a is num && b is num) return a == b;
  if (a == null || a is String || a is bool) return a == b;
  return identical(a, b);
}

/// 可写属性的 JS 风格对象。
abstract interface class LegacyWritablePropertyObject
    implements LegacyPropertyObject {
  void writeProperty(String key, dynamic value);
}

/// 模拟 JS 的 `object[key] = value`；给数组设置的命名属性单独存放，不参与 JSON 序列化。
void legacySetProperty(dynamic object, String key, dynamic value) {
  if (legacyNullish(object)) throw ArgumentError('Cannot set property $key');
  if (object is LegacyWritablePropertyObject) {
    object.writeProperty(key, value);
    return;
  }
  if (object is Map) {
    object[key] = value;
    return;
  }
  if (object is List) {
    (legacyArrayNamedProperties[object] ??= <String, dynamic>{})[key] = value;
  }
}

/// 模拟 JS 数组 / 字符串的 `includes`。
bool legacyIncludes(dynamic value, dynamic item) {
  if (value is List)
    return value.any((element) => legacySameValueZero(element, item));
  if (value is String) return value.contains(legacyString(item));
  throw ArgumentError('includes is not a function');
}
