import 'legacy_undefined.dart';
import 'legacy_map.dart' show legacySameValueZero;
import 'legacy_string.dart' show legacyString;

/// Object.entries ordering for JSON objects; strings expose UTF-16 indices.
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

/// The for-of contract at the decoded initialization boundary.
Iterable<dynamic> legacyIterable(dynamic value) {
  if (value is List) return value;
  if (value is String) return value.runes.map(String.fromCharCode);
  throw ArgumentError('Value is not iterable');
}

bool legacyStrictEqual(dynamic a, dynamic b) {
  if (a is LegacyUndefined || b is LegacyUndefined)
    return a is LegacyUndefined && b is LegacyUndefined;
  if (a is num && b is num) return a == b;
  if (a == null || a is String || a is bool) return a == b;
  return identical(a, b);
}

abstract interface class LegacyWritablePropertyObject
    implements LegacyPropertyObject {
  void writeProperty(String key, dynamic value);
}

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

bool legacyIncludes(dynamic value, dynamic item) {
  if (value is List)
    return value.any((element) => legacySameValueZero(element, item));
  if (value is String) return value.contains(legacyString(item));
  throw ArgumentError('includes is not a function');
}
