import 'dart:collection';
import 'legacy_undefined.dart';

/// JS 的 SameValueZero 比较（Map / Set / includes 使用）：NaN 等于 NaN，+0 等于 -0，undefined 只等于 undefined，
/// 对象按引用比较。
bool legacySameValueZero(dynamic a, dynamic b) {
  if (a is LegacyUndefined || b is LegacyUndefined) {
    return a is LegacyUndefined && b is LegacyUndefined;
  }
  if (a is num && b is num) {
    return (a.isNaN && b.isNaN) || a.toDouble() == b.toDouble();
  }
  if (a == null || a is String || a is bool) return a == b;
  return identical(a, b);
}

int _hash(dynamic value) {
  if (value == null || value is LegacyUndefined) return 0;
  if (value is num) return value.isNaN ? 1 : value.toDouble().hashCode;
  if (value is String || value is bool) return value.hashCode;
  return identityHashCode(value);
}

/// 语义同 JS Map 的映射：保留原始 key（对象 key 按引用）和插入顺序，-0 存为 0。
/// 转成存储用的字符串 key 应在写存储时进行，不要在这个缓存层做。
Map<dynamic, V> legacyMap<V>() => _LegacyMap<V>();

class _LegacyMap<V> extends MapBase<dynamic, V> {
  final Map<dynamic, V> _entries = LinkedHashMap<dynamic, V>(
    equals: legacySameValueZero,
    hashCode: _hash,
  );
  @override
  V? operator [](Object? key) => _entries[key];
  @override
  void operator []=(dynamic key, V value) {
    _entries[key is num && key == 0 ? 0 : key] = value;
  }

  @override
  Iterable<dynamic> get keys => _entries.keys;
  @override
  void clear() => _entries.clear();
  @override
  V? remove(Object? key) => _entries.remove(key);
  @override
  bool containsKey(Object? key) => _entries.containsKey(key);
}

/// 语义同 JS Set 的集合（SameValueZero 比较，保留插入顺序）。
Set<dynamic> legacySet() =>
    LinkedHashSet<dynamic>(equals: legacySameValueZero, hashCode: _hash);
