import 'dart:collection';

/// Missing JavaScript property, kept distinct from an explicit JSON null.
/// Shared by SDK response readers and their search-state consumers.
abstract class LegacyUndefined {
  const LegacyUndefined();

  @override
  String toString() => 'undefined';
}

class LegacyMissing extends LegacyUndefined {
  const LegacyMissing();
}

const legacyUndefined = LegacyMissing();

bool legacyNullish(dynamic value) => value == null || value is LegacyUndefined;

abstract interface class LegacyPropertyObject {
  dynamic readProperty(String key);
}

/// Named properties do not participate in a JS array's JSON serialization.
final legacyArrayNamedProperties = Expando<Map<String, dynamic>>();

/// Ordinary JS property reads, including boxed JSON primitives.
dynamic legacyProperty(dynamic value, String key) {
  if (legacyNullish(value)) throw ArgumentError('Cannot read property $key');
  if (value is LegacyPropertyObject) return value.readProperty(key);
  if (value is LegacySongMap) return value.readProperty(key);
  if (value is Map) {
    return value.containsKey(key) ? value[key] : legacyUndefined;
  }
  if (value is List || value is String) {
    if (value is List && legacyArrayNamedProperties[value]?.containsKey(key) == true) {
      return legacyArrayNamedProperties[value]![key];
    }
    if (key == 'length') return value.length;
    final index = int.tryParse(key);
    if (index != null &&
        index >= 0 &&
        '$index' == key &&
        index < value.length) {
      return value[index];
    }
  }
  return legacyUndefined;
}

/// Exposes undefined as an absent/null field to Dart widgets and map codecs.
/// The backing slots preserve JS insertion order when an undefined field is
/// subsequently assigned (for example filterMusicList filling in singer).
/// Nested quality maps/entries retain their original references.
class LegacySongMap extends MapBase<String, dynamic> {
  LegacySongMap(this._properties);
  final Map<String, dynamic> _properties;

  dynamic readProperty(String key) =>
      _properties.containsKey(key) ? _properties[key] : legacyUndefined;

  @override
  dynamic operator [](Object? key) {
    final value = _properties[key];
    return value is LegacyUndefined ? null : value;
  }

  @override
  void operator []=(String key, dynamic value) => _properties[key] = value;

  @override
  Iterable<String> get keys =>
      _properties.keys.where((key) => _properties[key] is! LegacyUndefined);

  @override
  bool containsKey(Object? key) =>
      _properties.containsKey(key) && _properties[key] is! LegacyUndefined;

  @override
  void clear() => _properties.clear();

  @override
  dynamic remove(Object? key) {
    final value = _properties.remove(key);
    return value is LegacyUndefined ? null : value;
  }
}

Map<String, dynamic> legacySongObject(Map<String, dynamic> value) =>
    LegacySongMap(value);

/// Shallow object spread for song consumers, preserving hidden undefined slots.
/// Nullish/primitive metadata follows JavaScript object-spread semantics.
Map<String, dynamic> legacySongCopy(
  dynamic value, [
  Map<String, dynamic> overrides = const {},
]) {
  final Map<String, dynamic> properties;
  if (value is LegacySongMap) {
    properties = Map<String, dynamic>.from(value._properties);
  } else if (value is Map) {
    properties = Map<String, dynamic>.from(value);
  } else if (value is List || value is String) {
    properties = {for (var i = 0; i < value.length; i++) '$i': value[i]};
  } else {
    properties = {};
  }
  properties.addAll(overrides);
  return legacySongObject(properties);
}
