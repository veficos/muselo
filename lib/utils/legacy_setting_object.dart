import 'dart:collection';

import 'legacy_string.dart';
import 'legacy_undefined.dart';

int? _index(String key) {
  if (!RegExp(r'^(?:0|[1-9][0-9]{0,9})$').hasMatch(key)) return null;
  final value = int.parse(key);
  return value < 4294967295 ? value : null;
}

Iterable<String> _keys(Map<String, dynamic> properties) {
  final indices = properties.keys.where((key) => _index(key) != null).toList()
    ..sort((a, b) => _index(a)!.compareTo(_index(b)!));
  return [...indices, ...properties.keys.where((key) => _index(key) == null)];
}

/// Object spread/assignment for persisted JSON setting roots. A boxed
/// primitive keeps its value for JSON serialization; arrays also keep named
/// properties in memory although JSON.stringify only writes indexed elements.
class LegacySettingObject {
  final dynamic _primitive;
  final bool _array;
  final bool _string;
  final bool _object;
  final Map<String, dynamic> _properties;
  dynamic _prototype;
  bool _prototypeSetter = true;
  bool _prototypeChanged = false;
  int _length;

  LegacySettingObject(dynamic value)
    : _primitive = value is Map || value is List ? null : value,
      _array = value is List,
      _string = value is String,
      _object = value is Map || value is List,
      _length = value is List || value is String ? value.length : 0,
      _properties = value is Map
          ? Map<String, dynamic>.from(value)
          : value is List || value is String
          ? {for (var i = 0; i < value.length; i++) '$i': value[i]}
          : {};

  LegacySettingObject._box(LegacySettingObject value)
    : _primitive = value._primitive,
      _array = value._array,
      _string = value._string,
      _object = true,
      _properties = {...value._properties},
      _length = value._length,
      _prototype = value._prototype,
      _prototypeSetter = value._prototypeSetter,
      _prototypeChanged = value._prototypeChanged;

  dynamic read(String key) {
    if ((_array || _string) && key == 'length') return _length;
    if (_properties.containsKey(key)) return _properties[key];
    return _prototype == null
        ? legacyUndefined
        : legacyProperty(_prototype, key);
  }

  Map<String, dynamic> spread() => _SettingSpread({
    for (final key in _keys(_properties))
      if (key != '__proto__') key: _properties[key],
  }, _properties['__proto__']);

  LegacySettingObject assign(Map<String, dynamic> values) {
    final target = _object ? this : LegacySettingObject._box(this);
    for (final key in _keys(values)) {
      target._set(key, values[key]);
    }
    return target;
  }

  /// A strict direct property assignment does not box primitive targets as
  /// Object.assign does. Used by raw persisted authentication records.
  void setProperty(String key, dynamic value) {
    if (!_object) {
      if (key == '__proto__' && !legacyNullish(_primitive)) return;
      throw ArgumentError('Cannot assign property $key on primitive');
    }
    _set(key, value);
  }

  void _set(String key, dynamic value) {
    final index = _index(key);
    if (_string && (key == 'length' || index != null && index < _length)) {
      throw ArgumentError('Cannot assign read-only string property $key');
    }
    if (_array) {
      if (key == 'length') {
        final length = legacyJsonNumber(value);
        if (!length.isFinite ||
            length < 0 ||
            length > 4294967295 ||
            length != length.truncateToDouble()) {
          throw RangeError('Invalid array length');
        }
        _length = length.toInt();
        _properties.removeWhere((key, _) => (_index(key) ?? -1) >= _length);
        return;
      }
      if (index != null && index >= _length) _length = index + 1;
    }
    if (key == '__proto__' &&
        !_properties.containsKey(key) &&
        _prototypeSetter) {
      if (value == null || value is Map || value is List) {
        _prototype = value;
        _prototypeChanged = true;
        _prototypeSetter =
            value != null && !(value is Map && value.containsKey('__proto__'));
      }
      return;
    }
    _properties[key] = value;
  }

  dynamic get jsonValue {
    if (_array) return _SettingArray(_properties, _length, _prototype);
    if (_primitive == null) {
      return {for (final key in _keys(_properties)) key: _properties[key]};
    }
    if (_primitive is bool) return _primitive;
    if (_prototypeChanged) {
      if (_prototype == null ||
          _properties.containsKey('toString') ||
          _prototype is Map && (_prototype as Map).containsKey('toString')) {
        throw ArgumentError('Cannot convert object to primitive value');
      }
      final String text;
      if (_prototype is List && !_properties.containsKey('join')) {
        final value = legacyJsonNumber(read('length'));
        final length = value.isNaN || value <= 0 ? 0 : value.floor();
        text = [
          for (var i = 0; i < length; i++)
            legacyNullish(read('$i')) ? '' : legacyString(read('$i')),
        ].join(',');
      } else {
        text = '[object ${_string ? 'String' : 'Number'}]';
      }
      return _string ? text : legacyJsonNumber(text);
    }
    if (_properties.containsKey('toString') &&
        _properties.containsKey('valueOf')) {
      throw ArgumentError('Cannot convert object to primitive value');
    }
    return _primitive;
  }
}

class _SettingArray extends ListBase<dynamic> {
  final Map<String, dynamic> properties;
  final int _length;
  final dynamic prototype;
  _SettingArray(this.properties, this._length, this.prototype);
  @override
  int get length => _length;
  @override
  set length(int value) => throw UnsupportedError('Read-only serialization');
  @override
  dynamic operator [](int index) => properties.containsKey('$index')
      ? properties['$index']
      : prototype == null
      ? null
      : legacyProperty(prototype, '$index');
  @override
  void operator []=(int index, dynamic value) =>
      throw UnsupportedError('Read-only serialization');
}

class _SettingSpread extends MapBase<String, dynamic>
    implements LegacyPropertyObject {
  final Map<String, dynamic> _own;
  final dynamic _prototype;
  _SettingSpread(this._own, dynamic prototype)
    : _prototype = prototype is Map || prototype is List ? prototype : null;
  @override
  dynamic readProperty(String key) => _own.containsKey(key)
      ? _own[key]
      : _prototype == null
      ? legacyUndefined
      : legacyProperty(_prototype, key);
  @override
  dynamic operator [](Object? key) {
    final value = key is String ? readProperty(key) : legacyUndefined;
    return value is LegacyUndefined ? null : value;
  }

  @override
  void operator []=(String key, dynamic value) => _own[key] = value;
  @override
  Iterable<String> get keys => _own.keys;
  @override
  bool containsKey(Object? key) => _own.containsKey(key);
  @override
  void clear() => _own.clear();
  @override
  dynamic remove(Object? key) => _own.remove(key);
}
