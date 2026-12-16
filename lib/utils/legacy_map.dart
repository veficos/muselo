import 'dart:collection';
import 'legacy_undefined.dart';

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

/// JS Map preserves object keys and insertion order. Storage string conversion
/// belongs at the storage-key boundary, never at this cache boundary.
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

Set<dynamic> legacySet() =>
    LinkedHashSet<dynamic>(equals: legacySameValueZero, hashCode: _hash);
