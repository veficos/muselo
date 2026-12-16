import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

import '../../../config/legacy_values.dart' show legacyTruthy, legacyNumber;
import '../../../utils/legacy_error.dart';
import '../../../utils/legacy_map.dart' show legacySameValueZero;
import '../../../utils/legacy_string.dart' show legacyString;
import '../../../utils/legacy_undefined.dart';
import 'script_blob.dart';

/// RN request.js's blobToBuffer, including the Reader retained by a rejection.
Future<String> readScriptBlobAsBase64(ScriptBlob blob) {
  final result = Completer<String>();
  final reader = ScriptReaderFailure();
  reader['onerror'] = (ScriptReaderErrorEvent event) {
    if (!result.isCompleted) result.completeError(event);
  };
  reader['onload'] = (ScriptReaderErrorEvent event) {
    final data = reader.result as String;
    if (!result.isCompleted) {
      result.complete(data.substring(data.indexOf('base64,') + 7));
    }
  };
  _callReaderFunction(reader['readAsDataURL'], reader, [blob]);
  return result.future;
}

bool _sameValue(dynamic a, dynamic b) {
  if (a is num && b is num && a == 0 && b == 0) return a.isNegative == b.isNegative;
  return legacySameValueZero(a, b);
}

/// A translated JS callback whose receiver is supplied by the property caller.
/// This is a local bridge value, not a general JavaScript function runtime.
class ScriptReaderFunction extends ScriptReaderProperties {
  ScriptReaderFunction(this._invoke);
  ScriptReaderFunction.builtin(this._invoke, String name, int length) {
    _own['length'] = _Property.data(length, writable: false, enumerable: false);
    _own['name'] = _Property.data(name, writable: false, enumerable: false);
  }
  bool get isConstructible => false;
  dynamic constructWithArguments(List<dynamic> arguments) =>
      throw const LegacyError('Function is not a constructor', name: 'TypeError');
  final dynamic Function(dynamic receiver, List<dynamic> arguments) _invoke;
  dynamic callWithReceiver(dynamic receiver, List<dynamic> arguments) =>
      _invoke(receiver, arguments);
}

bool _readerCallable(dynamic value) => value is Function || value is ScriptReaderFunction;
class _ReaderInvocation {
  _ReaderInvocation(this.function, this.callerStack);
  final dynamic function;
  final StackTrace callerStack;
}
final _readerInvocations = <_ReaderInvocation>[];

dynamic _withReaderInvocation(dynamic function, dynamic Function() invoke) {
  final invocation = _ReaderInvocation(function, StackTrace.current);
  _readerInvocations.add(invocation);
  try { return invoke(); }
  finally { _readerInvocations.removeLast(); }
}

dynamic _callReaderFunction(dynamic function, dynamic receiver, List<dynamic> arguments) {
  if (!_readerCallable(function)) {
    throw const LegacyError('Value is not callable', name: 'TypeError');
  }
  return _withReaderInvocation(function, () {
    if (function is ScriptReaderFunction) return function.callWithReceiver(receiver, arguments);
    return Function.apply(function as Function, arguments);
  });
}

class _Property {
  _Property.data(this.value, {this.writable = true, this.enumerable = true,
    this.configurable = true}) : accessor = false, getter = null, setter = null;
  _Property.accessor(this.getter, this.setter, {this.enumerable = true,
    this.configurable = true}) : accessor = true, value = legacyUndefined, writable = false;
  dynamic value;
  bool writable, enumerable, configurable;
  final dynamic getter;
  final dynamic setter;
  final bool accessor;
  dynamic read(dynamic receiver) => accessor
      ? (getter == null ? legacyUndefined : _callReaderFunction(getter, receiver, const [])) : value;
  Map<String, dynamic> descriptor() => {
    if (accessor) ...{'get': getter ?? legacyUndefined, 'set': setter ?? legacyUndefined}
    else ...{'value': value, 'writable': writable},
    'enumerable': enumerable, 'configurable': configurable,
  };
}

/// JS property operations at the internal translated-object boundary. Own
/// non-enumerable slots remain visible to reads/containsKey, but not Map JSON.
abstract class ScriptReaderProperties extends MapBase<String, dynamic>
    implements LegacyPropertyObject {
  final _own = <String, _Property>{};
  bool _prototypeOverridden = false;
  ScriptReaderProperties? _overriddenPrototype;
  ScriptReaderProperties? _effectivePrototype(ScriptReaderProperties? original) =>
      _prototypeOverridden ? _overriddenPrototype : original;
  Iterable<String> get ownPropertyNames => _own.keys;

  dynamic get propertyPrototype => null;
  ScriptReaderProperties? getPropertyOwner(String key) =>
      _own.containsKey(key) ? this : propertyPrototype?.getPropertyOwner(key);

  bool _hasOwnProperty([dynamic key = legacyUndefined]) =>
      _own.containsKey(_readerErrorStringValue(key));
  bool _propertyIsEnumerable([dynamic key = legacyUndefined]) =>
      _own[_readerErrorStringValue(key)]?.enumerable == true;
  ScriptReaderProperties _valueOf() => this;
  dynamic inheritedProperty(String key) {
    ScriptReaderProperties? prototype = this;
    while (prototype != null) {
      if (prototype is _ReaderObjectPrototype || prototype._prototypeOverridden ||
          prototype is ScriptReaderObject && !prototype._legacyDetachedFallback) return legacyUndefined;
      prototype = prototype.propertyPrototype;
    }
    return switch (key) {
      'hasOwnProperty' => _hasOwnProperty,
      'propertyIsEnumerable' => _propertyIsEnumerable,
      'valueOf' => _valueOf,
      _ => legacyUndefined,
    };
  }
  bool inheritedReadOnly(String key) => false;
  bool writeInherited(String key, dynamic value) => false;

  @override
  dynamic readProperty(String key) {
    final owner = getPropertyOwner(key);
    return owner != null ? owner._own[key]!.read(this) : inheritedProperty(key);
  }
  @override
  dynamic operator [](Object? key) =>
      key is String ? readProperty(key) : legacyUndefined;
  @override
  bool containsKey(Object? key) => _own.containsKey(key);
  @override
  Iterable<String> get keys =>
      _own.keys.where((key) => _own[key]!.enumerable);

  Map<String, dynamic>? getOwnPropertyDescriptor(String key) =>
      _own[key]?.descriptor();

  void defineProperty(String key, Map<String, dynamic> descriptor) {
    descriptor = Map<String, dynamic>.from(descriptor);
    for (final flag in ['writable', 'enumerable', 'configurable']) {
      if (descriptor.containsKey(flag)) descriptor[flag] = legacyTruthy(descriptor[flag]);
    }
    for (final slot in ['get', 'set']) {
      if (!descriptor.containsKey(slot)) continue;
      final callback = descriptor[slot];
      if (callback is LegacyUndefined) {
        descriptor[slot] = null;
      } else if (!_readerCallable(callback)) {
        throw const LegacyError('Property accessor must be callable', name: 'TypeError');
      }
    }
    final old = _own[key];
    final accessor = descriptor.containsKey('get') || descriptor.containsKey('set');
    if (accessor && (descriptor.containsKey('value') || descriptor.containsKey('writable'))) {
      throw const LegacyError('Invalid property descriptor', name: 'TypeError');
    }
    if (old != null && !old.configurable) {
      if (descriptor['configurable'] == true ||
          descriptor.containsKey('enumerable') && descriptor['enumerable'] != old.enumerable ||
          accessor != old.accessor && (accessor || descriptor.containsKey('value') || descriptor.containsKey('writable')) ||
          !old.accessor && !old.writable &&
              (descriptor['writable'] == true || descriptor.containsKey('value') && !_sameValue(descriptor['value'], old.value)) ||
          old.accessor && (descriptor.containsKey('get') && descriptor['get'] != old.getter ||
              descriptor.containsKey('set') && descriptor['set'] != old.setter)) {
        throw LegacyError('Cannot redefine property: $key', name: 'TypeError');
      }
    }
    final isAccessor = accessor || old?.accessor == true &&
        !descriptor.containsKey('value') && !descriptor.containsKey('writable');
    _own[key] = isAccessor
        ? _Property.accessor(
            descriptor.containsKey('get') ? descriptor['get'] : old?.getter,
            descriptor.containsKey('set') ? descriptor['set'] : old?.setter,
            enumerable: descriptor['enumerable'] as bool? ?? old?.enumerable ?? false,
            configurable: descriptor['configurable'] as bool? ?? old?.configurable ?? false)
        : _Property.data(descriptor.containsKey('value') ? descriptor['value'] : old == null ? legacyUndefined : old.value,
            writable: descriptor['writable'] as bool? ?? old?.writable ?? false,
            enumerable: descriptor['enumerable'] as bool? ?? old?.enumerable ?? false,
            configurable: descriptor['configurable'] as bool? ?? old?.configurable ?? false);
  }

  @override
  void operator []=(String key, dynamic value) => _assignProperty(key, value);

  void _assignProperty(String key, dynamic value, {bool strict = true}) {
    final property = _own[key];
    if (property != null) {
      if (property.accessor && property.setter != null) {
        _callReaderFunction(property.setter, this, [value]);
      } else if (!property.accessor && property.writable) {
        property.value = value;
      } else {
        if (strict) throw LegacyError('Cannot assign to read only property $key', name: 'TypeError');
        return;
      }
      return;
    }
    final inheritedOwner = propertyPrototype?.getPropertyOwner(key);
    if (inheritedOwner != null) {
      final inherited = inheritedOwner._own[key]!;
      if (inherited.accessor) {
        if (inherited.setter == null) {
          if (strict) throw LegacyError('Cannot set property $key which has only a getter', name: 'TypeError');
          return;
        }
        _callReaderFunction(inherited.setter, this, [value]);
        return;
      }
      if (!inherited.writable) {
        if (strict) throw LegacyError('Cannot assign to read only property $key', name: 'TypeError');
        return;
      }
      _own[key] = _Property.data(value);
      return;
    }
    if (writeInherited(key, value)) return;
    if (inheritedReadOnly(key)) {
      if (strict) throw LegacyError('Cannot set property $key which has only a getter', name: 'TypeError');
      return;
    }
    _own[key] = _Property.data(value);
  }

  bool deleteProperty(String key) {
    if (_own[key]?.configurable == false) return false;
    _own.remove(key);
    return true;
  }
  @override
  dynamic remove(Object? key) {
    if (key is! String || !_own.containsKey(key)) return legacyUndefined;
    final value = _own[key]!.read(this);
    if (!deleteProperty(key)) {
      throw LegacyError('Cannot delete property $key', name: 'TypeError');
    }
    return value;
  }
  @override
  void clear() {
    for (final key in _own.keys.toList()) remove(key);
  }
}

String _readerErrorStringValue(dynamic value, [Set<Object>? activeArrays]) {
  if (legacyNullish(value) || value is String || value is num || value is bool) {
    return legacyString(value);
  }
  if (value is Map || value is List || value is LegacyPropertyObject) {
    for (final method in ['toString', 'valueOf']) {
      var callback = legacyProperty(value, method);
      final hasOwn = value is Map ? value.containsKey(method)
          : value is List && legacyArrayNamedProperties[value]?.containsKey(method) == true;
      if (callback is LegacyUndefined && !hasOwn) {
        callback = method == 'toString'
            ? () {
                if (value is! List && value is! ScriptReaderArray) return '[object Object]';
                final join = legacyProperty(value, 'join');
                if (join is! LegacyUndefined || legacyArrayNamedProperties[value]?.containsKey('join') == true) {
                  return _readerCallable(join) ? _callReaderFunction(join, value, const []) : '[object Array]';
                }
                final active = activeArrays ?? Set<Object>.identity();
                if (!active.add(value)) return '';
                try {
                  final elements = value is ScriptReaderArray ? value.elements : value as List;
                  return elements.map((item) => legacyNullish(item) ? ''
                      : _readerErrorStringValue(item, active)).join(',');
                } finally { active.remove(value); }
              }
            : () => value;
      }
      if (!_readerCallable(callback)) continue;
      final result = _callReaderFunction(callback, value, const []);
      if (legacyNullish(result) || result is String || result is num || result is bool) {
        return legacyString(result);
      }
    }
    throw const LegacyError('Cannot convert object to primitive value', name: 'TypeError');
  }
  return legacyString(value);
}

String _readerErrorToString(dynamic receiver) {
  if (legacyNullish(receiver) || receiver is String || receiver is num || receiver is bool) {
    throw const LegacyError('Error.prototype.toString requires an object', name: 'TypeError');
  }
  final nameValue = legacyProperty(receiver, 'name');
  final name = nameValue is LegacyUndefined ? 'Error' : _readerErrorStringValue(nameValue);
  final messageValue = legacyProperty(receiver, 'message');
  final message = messageValue is LegacyUndefined ? '' : _readerErrorStringValue(messageValue);
  if (name.isEmpty) return message;
  if (message.isEmpty) return name;
  return '$name: $message';
}

/// Ordinary translated objects needing actual property-descriptor semantics.
class ScriptReaderObject extends ScriptReaderProperties {
  @override
  ScriptReaderProperties? get propertyPrototype => _prototype;
  ScriptReaderProperties? _prototype;
  bool _legacyDetachedFallback = true;
  ScriptReaderObject([Map<String, dynamic> initial = const {}, ScriptReaderProperties? prototype])
      : _prototype = prototype {
    for (final entry in initial.entries) {
      _own[entry.key] = _Property.data(entry.value);
    }
  }
}

int? _readerArrayIndex(String key) {
  final number = int.tryParse(key);
  return number != null && number >= 0 && number < 4294967295 && '$number' == key ? number : null;
}

num _readerNumberValue(dynamic value) {
  if (legacyNullish(value) || value is String || value is num || value is bool) return legacyNumber(value);
  for (final method in ['valueOf', 'toString']) {
    var callback = legacyProperty(value, method);
    final own = value is Map && value.containsKey(method);
    if (callback is LegacyUndefined && !own) {
      callback = method == 'valueOf' ? () => value : () => _readerErrorStringValue(value);
    }
    if (!_readerCallable(callback)) continue;
    final primitive = _callReaderFunction(callback, value, const []);
    if (legacyNullish(primitive) || primitive is String || primitive is num || primitive is bool) {
      return legacyNumber(primitive);
    }
  }
  throw const LegacyError('Cannot convert object to primitive value', name: 'TypeError');
}

/// An array's indexed slots and length share the same real descriptor storage.
/// This is not a complete Array.prototype implementation.
class ScriptReaderArray extends ScriptReaderObject {
  ScriptReaderArray([List<dynamic> values = const []]) {
    for (var index = 0; index < values.length; index++) {
      _own['$index'] = _Property.data(values[index]);
    }
    _own['length'] = _Property.data(values.length, enumerable: false, configurable: false);
  }
  int get length => _own['length']!.value as int;
  Iterable<dynamic> get elements sync* {
    for (var index = 0; index < length; index++) yield readProperty('$index');
  }
  @override
  Iterable<String> get ownPropertyNames {
    final indices = _own.keys.where((key) => _readerArrayIndex(key) != null).toList()
      ..sort((a, b) => _readerArrayIndex(a)!.compareTo(_readerArrayIndex(b)!));
    return [...indices, ..._own.keys.where((key) => _readerArrayIndex(key) == null)];
  }
  @override
  Iterable<String> get keys => ownPropertyNames.where((key) => _own[key]!.enumerable);
  @override
  dynamic operator [](Object? key) => super[key is num ? _readerErrorStringValue(key) : key];
  @override
  void operator []=(String key, dynamic value) {
    if (key == 'length') {
      if (!_own['length']!.writable) throw const LegacyError('Cannot assign array length', name: 'TypeError');
      defineProperty(key, {'value': value});
      return;
    }
    final index = _readerArrayIndex(key);
    if (index != null && index >= length && !_own['length']!.writable) {
      throw const LegacyError('Cannot extend an array with readonly length', name: 'TypeError');
    }
    super[key] = value;
    if (index != null && index >= length && _own.containsKey(key)) _own['length']!.value = index + 1;
  }
  @override
  void defineProperty(String key, Map<String, dynamic> descriptor) {
    if (key != 'length' || !descriptor.containsKey('value')) {
      final index = _readerArrayIndex(key);
      if (index != null && index >= length && !_own['length']!.writable) {
        throw const LegacyError('Cannot extend an array with readonly length', name: 'TypeError');
      }
      super.defineProperty(key, descriptor);
      if (index != null && index >= length) _own['length']!.value = index + 1;
      return;
    }
    final firstNumber = _readerNumberValue(descriptor['value']);
    final unsigned = firstNumber.isFinite ? (firstNumber.toDouble().truncateToDouble() % 4294967296).toInt() : 0;
    final secondNumber = _readerNumberValue(descriptor['value']);
    if (unsigned != secondNumber) throw const LegacyError('Invalid array length', name: 'RangeError');
    final replacement = Map<String, dynamic>.from(descriptor)..['value'] = unsigned;
    final oldLength = length;
    if (unsigned >= oldLength) { super.defineProperty(key, replacement); return; }
    if (!_own['length']!.writable) throw const LegacyError('Cannot change readonly array length', name: 'TypeError');
    final makeReadonly = replacement.containsKey('writable') && !legacyTruthy(replacement['writable']);
    if (makeReadonly) replacement['writable'] = true;
    super.defineProperty(key, replacement);
    final deletedIndices = _own.keys.map(_readerArrayIndex).whereType<int>()
        .where((index) => index >= unsigned).toList()..sort((a, b) => b.compareTo(a));
    for (final index in deletedIndices) {
      if (!deleteProperty('$index')) {
        _own['length']!.value = index + 1;
        if (makeReadonly) _own['length']!.writable = false;
        throw const LegacyError('Cannot delete array element', name: 'TypeError');
      }
    }
    if (makeReadonly) _own['length']!.writable = false;
  }
  @override
  String toString() => _readerErrorStringValue(this);
}

final _readerObjectPrototype = _ReaderObjectPrototype();

class _ReaderPrimitiveBox extends ScriptReaderProperties {
  _ReaderPrimitiveBox(this.primitive, {this.isPrototype = false}) {
    if (primitive is String) {
      final text = primitive as String;
      for (var index = 0; index < text.length; index++) {
        _own['$index'] = _Property.data(text[index], writable: false, configurable: false);
      }
      _own['length'] = _Property.data(text.length, writable: false,
          enumerable: false, configurable: false);
    }
    if (isPrototype) {
      _own['constructor'] = _Property.data(_ReaderPrimitiveConstructor(kind, this), enumerable: false);
      for (final name in ['valueOf', 'toString']) {
        _own[name] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) {
          final value = _readerPrimitiveValue(receiver, kind);
          return name == 'valueOf' ? value : _readerErrorStringValue(value);
        }, name, 0), enumerable: false);
      }
    }
  }
  final dynamic primitive;
  final bool isPrototype;
  String get kind => primitive is String ? 'String' : primitive is bool ? 'Boolean' : 'Number';
  @override
  ScriptReaderProperties get propertyPrototype => isPrototype
      ? _readerObjectPrototype
      : primitive is String ? _readerStringPrototype
      : primitive is bool ? _readerBooleanPrototype : _readerNumberPrototype;

  @override
  void defineProperty(String key, Map<String, dynamic> descriptor) {
    final old = _own[key];
    if (primitive is String && old != null && !old.configurable && !old.writable &&
        (legacyTruthy(descriptor['writable']) ||
         descriptor.containsKey('value') && !_sameValue(descriptor['value'], old.value))) {
      throw const LegacyError('property is not writable', name: 'TypeError');
    }
    super.defineProperty(key, descriptor);
  }
}

final _readerStringPrototype = _ReaderPrimitiveBox('', isPrototype: true);
final _readerBooleanPrototype = _ReaderPrimitiveBox(false, isPrototype: true);
final _readerNumberPrototype = _ReaderPrimitiveBox(0, isPrototype: true);

dynamic _readerPrimitiveValue(dynamic receiver, String kind) {
  final value = receiver is _ReaderPrimitiveBox ? receiver.primitive : receiver;
  if (kind == 'String' && value is String || kind == 'Boolean' && value is bool ||
      kind == 'Number' && value is num) return value;
  throw LegacyError(switch (kind) {
    'String' => 'String.prototype.toString() called on non-string object',
    'Boolean' => 'Boolean.prototype.valueOf() can only be used on Boolean',
    _ => 'Number.prototype.valueOf() can only be used on Numbers',
  }, name: 'TypeError');
}

dynamic _readerPrimitiveConvert(String kind, List<dynamic> arguments) {
  final value = arguments.isEmpty ? legacyUndefined : arguments[0];
  return switch (kind) {
    'String' => arguments.isEmpty ? '' : _readerErrorStringValue(value),
    'Boolean' => legacyTruthy(value),
    _ => arguments.isEmpty ? 0 : _readerNumberValue(value),
  };
}

class _ReaderPrimitiveConstructor extends ScriptReaderFunction {
  _ReaderPrimitiveConstructor(this.kind, ScriptReaderProperties prototype)
      : super.builtin((receiver, arguments) => _readerPrimitiveConvert(kind, arguments), kind, 1) {
    _own['prototype'] = _Property.data(prototype, writable: false,
        enumerable: false, configurable: false);
  }
  final String kind;
  @override
  bool get isConstructible => true;
  @override
  dynamic constructWithArguments(List<dynamic> arguments) =>
      _ReaderPrimitiveBox(_readerPrimitiveConvert(kind, arguments));
}

dynamic _readerObjectConstruct(List<dynamic> arguments) {
  final value = arguments.isEmpty ? legacyUndefined : arguments[0];
  if (legacyNullish(value)) return ScriptReaderObject(const {}, _readerObjectPrototype);
  if (value is ScriptReaderProperties || value is Map || value is List || value is Function) return value;
  if (value is String || value is bool || value is num) return _ReaderPrimitiveBox(value);
  throw UnsupportedError('Primitive Object boxing is outside the translated Reader contract');
}

class _ReaderObjectConstructor extends ScriptReaderFunction {
  @override
  bool get isConstructible => true;
  _ReaderObjectConstructor(ScriptReaderProperties prototype)
      : super.builtin((receiver, arguments) => _readerObjectConstruct(arguments), 'Object', 1) {
    _own['prototype'] = _Property.data(prototype, writable: false, enumerable: false, configurable: false);
    _own['create'] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) {
      final prototype = arguments.isEmpty ? legacyUndefined : arguments[0];
      if (prototype != null && prototype is! ScriptReaderProperties) {
        throw const LegacyError('Object prototype may only be an Object or null', name: 'TypeError');
      }
      final object = ScriptReaderObject(const {}, prototype as ScriptReaderProperties?)
        .._legacyDetachedFallback = false;
      final properties = arguments.length < 2 ? legacyUndefined : arguments[1];
      if (properties is! LegacyUndefined) {
        final descriptors = _readerObjectReceiver(properties);
        final names = descriptors.ownPropertyNames.toList();
        final indices = names.where((key) => _readerArrayIndex(key) != null).toList()
          ..sort((a, b) => _readerArrayIndex(a)!.compareTo(_readerArrayIndex(b)!));
        final converted = <String, Map<String, dynamic>>{};
        for (final key in [...indices, ...names.where((key) => _readerArrayIndex(key) == null)]) {
          final own = descriptors.getOwnPropertyDescriptor(key);
          if (own == null || own['enumerable'] != true) continue;
          converted[key] = _descriptor(descriptors[key]);
        }
        for (final entry in converted.entries) {
          object.defineProperty(entry.key, entry.value);
        }
      }
      return object;
    }, 'create', 2), enumerable: false);
    _own['defineProperty'] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) {
      final object = arguments.isEmpty ? legacyUndefined : arguments[0];
      if (object is! ScriptReaderProperties) {
        throw const LegacyError('Object.defineProperty called on non-object', name: 'TypeError');
      }
      final key = _readerErrorStringValue(arguments.length < 2 ? legacyUndefined : arguments[1]);
      final descriptor = _descriptor(arguments.length < 3 ? legacyUndefined : arguments[2]);
      object.defineProperty(key, descriptor);
      return object;
    }, 'defineProperty', 3), enumerable: false);
    _own['getPrototypeOf'] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) =>
        _readerObjectReceiver(arguments.isEmpty ? legacyUndefined : arguments[0]).propertyPrototype,
        'getPrototypeOf', 1), enumerable: false);
    _own['keys'] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) {
      final object = _readerObjectReceiver(arguments.isEmpty ? legacyUndefined : arguments[0]);
      final names = object.keys.toList();
      final indices = names.where((key) => _readerArrayIndex(key) != null).toList()
        ..sort((a, b) => _readerArrayIndex(a)!.compareTo(_readerArrayIndex(b)!));
      return [...indices, ...names.where((key) => _readerArrayIndex(key) == null)];
    }, 'keys', 1), enumerable: false);
    _own['getOwnPropertyDescriptor'] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) {
      final object = _readerObjectReceiver(arguments.isEmpty ? legacyUndefined : arguments[0]);
      final key = _readerErrorStringValue(arguments.length < 2 ? legacyUndefined : arguments[1]);
      final descriptor = object.getOwnPropertyDescriptor(key);
      return descriptor == null ? legacyUndefined
          : ScriptReaderObject(descriptor, _readerObjectPrototype);
    }, 'getOwnPropertyDescriptor', 2), enumerable: false);
  }
  @override
  dynamic constructWithArguments(List<dynamic> arguments) => _readerObjectConstruct(arguments);
  static Map<String, dynamic> _descriptor(dynamic descriptor) {
    if (descriptor is! ScriptReaderProperties && descriptor is! Map) {
      throw const LegacyError('Property description must be an object', name: 'TypeError');
    }
    final result = <String, dynamic>{};
    for (final field in ['enumerable', 'configurable', 'value', 'writable', 'get', 'set']) {
      final present = descriptor is ScriptReaderProperties
          ? descriptor.getPropertyOwner(field) != null : (descriptor as Map).containsKey(field);
      if (!present) continue;
      final value = legacyProperty(descriptor, field);
      if ((field == 'get' || field == 'set') && value is! LegacyUndefined && !_readerCallable(value)) {
        throw const LegacyError('Property accessor must be callable', name: 'TypeError');
      }
      result[field] = field == 'enumerable' || field == 'configurable' || field == 'writable'
          ? legacyTruthy(value) : value;
    }
    if ((result.containsKey('get') || result.containsKey('set')) &&
        (result.containsKey('value') || result.containsKey('writable'))) {
      throw const LegacyError('Invalid property descriptor', name: 'TypeError');
    }
    return result;
  }
}

String _readerObjectTag(dynamic receiver) {
  if (receiver is _ReaderPrimitiveBox) return '[object ${receiver.kind}]';
  if (receiver is LegacyUndefined) return '[object Undefined]';
  if (receiver == null) return '[object Null]';
  if (receiver is ScriptReaderNativeError) return '[object Error]';
  if (receiver is ScriptReaderArray || receiver is List) return '[object Array]';
  if (_readerCallable(receiver)) return '[object Function]';
  if (receiver is String) return '[object String]';
  if (receiver is num) return '[object Number]';
  if (receiver is bool) return '[object Boolean]';
  return '[object Object]';
}

ScriptReaderProperties _readerObjectReceiver(dynamic receiver) {
  if (legacyNullish(receiver)) {
    throw LegacyError('Cannot convert ${receiver == null ? 'null' : 'undefined'} value to object', name: 'TypeError');
  }
  if (receiver is ScriptReaderProperties) return receiver;
  if (receiver is String || receiver is bool || receiver is num) return _ReaderPrimitiveBox(receiver);
  throw UnsupportedError('Receiver is outside the translated Reader object contract');
}

LegacyUndefined _readerSetPrototype(dynamic receiver, dynamic prototype) {
  final object = _readerObjectReceiver(receiver);
  if (prototype != null && prototype is! ScriptReaderProperties) return legacyUndefined;
  if (identical(object.propertyPrototype, prototype)) {
    if (object is ScriptReaderObject) object._legacyDetachedFallback = false;
    return legacyUndefined;
  }
  for (var parent = prototype as ScriptReaderProperties?; parent != null; parent = parent.propertyPrototype) {
    if (identical(parent, object)) throw const LegacyError('Prototype cycle detected', name: 'TypeError');
  }
  if (object is ScriptReaderObject) {
    object._prototype = prototype;
    object._legacyDetachedFallback = false;
  } else if (object is ScriptReaderFailure || object is ScriptReaderErrorEvent ||
      object is ScriptReaderNativeError) {
    object._overriddenPrototype = prototype;
    object._prototypeOverridden = true;
  } else {
    throw UnsupportedError('Prototype mutation is not translated for this object');
  }
  return legacyUndefined;
}

class _ReaderObjectPrototype extends ScriptReaderProperties {
  _ReaderObjectPrototype() {
    _own['constructor'] = _Property.data(_ReaderObjectConstructor(this), enumerable: false);
    _own['toString'] = _Property.data(ScriptReaderFunction.builtin(
        (receiver, arguments) => _readerObjectTag(receiver), 'toString', 0), enumerable: false);
    _own['toLocaleString'] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) {
      final object = _readerObjectReceiver(receiver);
      final method = object['toString'];
      if (!_readerCallable(method)) throw const LegacyError('toString must be callable', name: 'TypeError');
      return _callReaderFunction(method, receiver, const []);
    }, 'toLocaleString', 0), enumerable: false);
    for (final name in ['valueOf', 'hasOwnProperty', 'propertyIsEnumerable']) {
      _own[name] = _Property.data(ScriptReaderFunction((receiver, arguments) {
        final object = legacyNullish(receiver)
            ? receiver as ScriptReaderProperties : _readerObjectReceiver(receiver);
        final key = arguments.isEmpty ? legacyUndefined : arguments[0];
        return switch (name) {
          'hasOwnProperty' => object._hasOwnProperty(key),
          'propertyIsEnumerable' => object._propertyIsEnumerable(key),
          _ => object,
        };
      }), enumerable: false);
    }
    _own['isPrototypeOf'] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) {
      final candidate = arguments.isEmpty ? legacyUndefined : arguments[0];
      if (candidate is! ScriptReaderProperties) return false;
      final object = _readerObjectReceiver(receiver);
      for (var parent = candidate.propertyPrototype; parent != null; parent = parent.propertyPrototype) {
        if (identical(object, parent)) return true;
      }
      return false;
    }, 'isPrototypeOf', 1), enumerable: false);
    _own['__proto__'] = _Property.accessor(
        ScriptReaderFunction((receiver, arguments) => _readerObjectReceiver(receiver).propertyPrototype),
        ScriptReaderFunction((receiver, arguments) => _readerSetPrototype(
            receiver, arguments.isEmpty ? legacyUndefined : arguments[0])), enumerable: false);
    for (final kind in ['Getter', 'Setter']) {
      final slot = kind == 'Getter' ? 'get' : 'set';
      final defineName = '__define${kind}__';
      _own[defineName] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) {
        final object = _readerObjectReceiver(receiver);
        final callback = arguments.length < 2 ? legacyUndefined : arguments[1];
        if (!_readerCallable(callback)) {
          throw LegacyError('$defineName ${kind.toLowerCase()} not callable', name: 'TypeError');
        }
        final key = _readerErrorStringValue(arguments.isEmpty ? legacyUndefined : arguments[0]);
        object.defineProperty(key, {slot: callback, 'enumerable': true, 'configurable': true});
        return legacyUndefined;
      }, defineName, 2), enumerable: false);
      final lookupName = '__lookup${kind}__';
      _own[lookupName] = _Property.data(ScriptReaderFunction.builtin((receiver, arguments) {
        final object = _readerObjectReceiver(receiver);
        final key = _readerErrorStringValue(arguments.isEmpty ? legacyUndefined : arguments[0]);
        final owner = object.getPropertyOwner(key);
        final descriptor = owner?._own[key];
        if (descriptor == null || !descriptor.accessor) return legacyUndefined;
        return (slot == 'get' ? descriptor.getter : descriptor.setter) ?? legacyUndefined;
      }, lookupName, 1), enumerable: false);
    }
    final properties = Map<String, _Property>.of(_own);
    _own..clear()..addEntries(const ['constructor', 'toString', 'toLocaleString',
      'valueOf', 'hasOwnProperty', 'isPrototypeOf', 'propertyIsEnumerable', '__proto__',
      '__defineGetter__', '__defineSetter__', '__lookupGetter__', '__lookupSetter__']
        .map((name) => MapEntry(name, properties[name]!)));
  }
  @override
  dynamic inheritedProperty(String key) => legacyUndefined;
}

class _NativeErrorDataPrototype extends ScriptReaderProperties {
  @override
  ScriptReaderProperties get propertyPrototype => _readerObjectPrototype;
  _NativeErrorDataPrototype() {
    _own['toString'] = _Property.data(ScriptReaderFunction.builtin(
      (receiver, arguments) => _readerErrorToString(receiver), 'toString', 0), enumerable: false);
    _own['name'] = _Property.data('Error', enumerable: false);
    _own['message'] = _Property.data('', enumerable: false);
    _own['constructor'] = _Property.data(_ReaderErrorConstructor(this), enumerable: false);
  }
}

final _readerStackFrames = Expando<StackTrace>('Reader native error stack');

LegacyUndefined _setReaderStack(dynamic receiver, dynamic value) {
  if (legacyNullish(receiver)) {
    throw const LegacyError('Cannot set stack on null or undefined', name: 'TypeError');
  }
  if (receiver is String || receiver is num || receiver is bool) return legacyUndefined;
  if (receiver is! ScriptReaderProperties) {
    throw const LegacyError('Receiver requires translated property storage', name: 'TypeError');
  }
  if (receiver._own['stack']?.configurable == false) return legacyUndefined;
  receiver._own['stack'] = _Property.data(value, enumerable: false);
  return legacyUndefined;
}

String _getReaderStack(dynamic receiver) {
  final frames = receiver is ScriptReaderProperties ? _readerStackFrames[receiver] : null;
  if (frames == null) {
    throw const LegacyError('Stack getter requires a captured stack', name: 'TypeError');
  }
  String header;
  try { header = _readerErrorToString(receiver); }
  catch (failure) {
    String detail;
    try {
      final failureName = legacyProperty(failure, 'name');
      final failureMessage = legacyProperty(failure, 'message');
      detail = failureName is LegacyUndefined
          ? failure.toString()
          : '${_readerErrorStringValue(failureName)}: ${_readerErrorStringValue(failureMessage)}';
    } catch (_) { detail = '<unavailable>'; }
    header = '<while converting error to string: $detail>';
  }
  final value = frames.toString().isEmpty ? header : '$header\n$frames';
  _setReaderStack(receiver, value);
  return value;
}

final _readerStackGetter = ScriptReaderFunction.builtin(
    (receiver, arguments) => _getReaderStack(receiver), '', 0);
final _readerStackSetter = ScriptReaderFunction.builtin(
    (receiver, arguments) => _setReaderStack(receiver, arguments.isEmpty ? legacyUndefined : arguments[0]), '', 1);

LegacyUndefined _captureReaderStack(List<dynamic> arguments) {
  final target = arguments.isEmpty ? legacyUndefined : arguments[0];
  if (target is! ScriptReaderProperties) {
    throw const LegacyError('captureStackTrace requires a translated property object', name: 'TypeError');
  }
  final boundary = arguments.length < 2 ? legacyUndefined : arguments[1];
  StackTrace frames = StackTrace.current;
  if (_readerCallable(boundary)) {
    frames = StackTrace.empty;
    for (final invocation in _readerInvocations.reversed.skip(1)) {
      if (identical(invocation.function, boundary)) {
        frames = invocation.callerStack;
        break;
      }
    }
  }
  _readerStackFrames[target] = frames;
  if (target._own['stack']?.configurable != false) {
    target._own['stack'] = _Property.accessor(_readerStackGetter, _readerStackSetter, enumerable: false);
  }
  return legacyUndefined;
}

class _ReaderErrorConstructor extends ScriptReaderFunction {
  @override
  bool get isConstructible => true;
  _ReaderErrorConstructor(ScriptReaderProperties prototype)
      : super.builtin((receiver, arguments) => ScriptReaderNativeError._constructed(arguments), 'Error', 1) {
    _own['prototype'] = _Property.data(prototype, writable: false, enumerable: false, configurable: false);
    _own['captureStackTrace'] = _Property.data(ScriptReaderFunction.builtin(
        (receiver, arguments) => _captureReaderStack(arguments), 'captureStackTrace', 2), enumerable: false);
  }
  @override
  ScriptReaderNativeError constructWithArguments(List<dynamic> arguments) =>
      ScriptReaderNativeError._constructed(arguments);
}

class ScriptReaderNativeError extends ScriptReaderProperties {
  static final _dataPrototype = _NativeErrorDataPrototype();
  @override
  ScriptReaderProperties? get propertyPrototype => _effectivePrototype(_dataPrototype);
  ScriptReaderNativeError._constructed(List<dynamic> arguments) {
    _readerStackFrames[this] = StackTrace.current;
    _own['stack'] = _Property.accessor(_readerStackGetter, _readerStackSetter, enumerable: false);
    final message = arguments.isEmpty ? legacyUndefined : arguments[0];
    if (message is! LegacyUndefined) {
      _own['message'] = _Property.data(_readerErrorStringValue(message), enumerable: false);
    }
    final options = arguments.length < 2 ? legacyUndefined : arguments[1];
    final hasCause = options is ScriptReaderProperties
        ? options.getPropertyOwner('cause') != null
        : options is Map && options.containsKey('cause');
    if (hasCause) _own['cause'] = _Property.data(legacyProperty(options, 'cause'), enumerable: false);
  }
  ScriptReaderNativeError(PlatformException error, [StackTrace? capturedStack]) {
    _readerStackFrames[this] = capturedStack ?? StackTrace.current;
    _own['stack'] = _Property.accessor(_readerStackGetter, _readerStackSetter, enumerable: false);
    final details = error.details;
    if (details is Map && details.containsKey('code') &&
        details.containsKey('message') && details.containsKey('userInfo') &&
        details.containsKey('nativeStackAndroid')) {
      for (final key in ['code', 'message', 'userInfo', 'nativeStackAndroid']) {
        _own[key] = _Property.data(details[key]);
      }
    } else {
      _own['message'] = _Property.data(error.message, enumerable: false);
      _own['code'] = _Property.data(error.code);
    }
  }
  @override
  String toString() => _readerErrorStringValue(this);
}

class _Listener {
  _Listener(this.callback, this.kind, this.passive, this.once);
  final dynamic callback;
  final int kind;
  final bool passive, once;
  _Listener? next;
}

final _readerModuleGlobal = ScriptReaderObject();
final _readerEventTargetPrototype = _ReaderEventTargetPrototype();
final _readerAttributePrototype = _ReaderAttributePrototype();
final _readerStatePrototype = _ReaderStatePrototype();

_ReaderTargetData _readerAttributeReceiver(dynamic receiver) {
  final state = receiver is ScriptReaderProperties ? _readerTargetStates[receiver] : null;
  if (state != null) return state;
  throw const LegacyError(
      "'this' is expected an EventTarget object, but got another value.",
      name: 'TypeError');
}

dynamic _invokeReaderTargetConstructor(
    dynamic receiver, List<dynamic> arguments, bool custom) {
  if (_readerPrototypeChainIncludes(receiver, _readerEventTargetPrototype._lexicalConstructor['prototype'])) {
    _initializeReaderTarget(receiver as ScriptReaderProperties);
    return legacyUndefined;
  }
  if (!custom && arguments.isNotEmpty) {
    final first = arguments[0];
    final List<dynamic> values;
    if (arguments.length == 1 && first is List) {
      values = List<dynamic>.from(first);
    } else if (arguments.length == 1 && first is ScriptReaderArray) {
      values = [for (var i = 0; i < (first['length'] as num); i++) first['$i']];
    } else {
      values = arguments;
    }
    final prototype = _ReaderAttributePrototype(values);
    return prototype['constructor'];
  }
  throw const LegacyError('Cannot call a class as a function', name: 'TypeError');
}

class _ReaderTargetConstructor extends ScriptReaderFunction {
  @override
  bool get isConstructible => true;
  _ReaderTargetConstructor(ScriptReaderProperties prototype, {required bool custom})
      : super.builtin((receiver, arguments) =>
          _invokeReaderTargetConstructor(receiver, arguments, custom),
          custom ? 'CustomEventTarget' : 'EventTarget', 0) {
    _own['prototype'] = _Property.data(prototype, enumerable: false, configurable: false);
  }
  @override
  ScriptReaderEventTarget constructWithArguments(List<dynamic> arguments) =>
      ScriptReaderEventTarget._(this['prototype'] as ScriptReaderProperties);
}

/// The inherited dispatch slot used by both exposed calls and read completion.
/// Other EventTarget members remain outside this bounded shared-owner model.
class _ReaderEventTargetPrototype extends ScriptReaderProperties {
  late final _ReaderTargetConstructor _lexicalConstructor;
  @override
  ScriptReaderProperties get propertyPrototype => _readerObjectPrototype;
  _ReaderEventTargetPrototype() {
    for (final method in ['addEventListener', 'removeEventListener']) {
      _own[method] = _Property.data(ScriptReaderFunction((receiver, arguments) {
        final listener = arguments.length > 1 ? arguments[1] : legacyUndefined;
        if (legacyNullish(listener)) return legacyUndefined;
        if (method == 'addEventListener' && !_readerCallable(listener) &&
            listener is! Map && listener is! LegacyPropertyObject) {
          throw const LegacyError("'listener' should be a function or an object.", name: 'TypeError');
        }
        final target = _readerAttributeReceiver(receiver);
        final type = arguments[0];
        final options = arguments.length > 2 ? arguments[2] : legacyUndefined;
        return method == 'addEventListener'
            ? target.addEventListener(type, listener, options)
            : target.removeEventListener(type, listener, options);
      }));
    }
    _own['dispatchEvent'] = _Property.data(ScriptReaderFunction((receiver, arguments) =>
        _readerAttributeReceiver(receiver).dispatchEvent(receiver as ScriptReaderProperties,
            arguments.isEmpty ? legacyUndefined : arguments[0])));
    _lexicalConstructor = _ReaderTargetConstructor(this, custom: false);
    _own['constructor'] = _Property.data(_lexicalConstructor, enumerable: false);
  }
}

/// Actual shared event-attribute slots on the pinned CustomEventTarget parent.
/// Accessors operate on the same listener chain used by normal HTTP callbacks.
class _ReaderAttributePrototype extends ScriptReaderProperties {
  @override
  ScriptReaderProperties get propertyPrototype => _readerEventTargetPrototype;
  _ReaderAttributePrototype([Iterable<dynamic> types = ScriptReaderFailure._events]) {
    _own['constructor'] = _Property.data(
        _ReaderTargetConstructor(this, custom: true), enumerable: false);
    for (final type in types) {
      _own['on${_readerErrorStringValue(type)}'] = _Property.accessor(
        ScriptReaderFunction((receiver, arguments) =>
            _readerAttributeReceiver(receiver)._attributeListener(type)),
        ScriptReaderFunction((receiver, arguments) {
          _readerAttributeReceiver(receiver)._setAttributeListener(
              type, arguments.isEmpty ? legacyUndefined : arguments[0]);
          return legacyUndefined;
        }),
      );
    }
  }
}

class _ReaderFileReaderConstructor extends ScriptReaderFunction {
  @override
  bool get isConstructible => true;
  _ReaderFileReaderConstructor(ScriptReaderProperties prototype)
      : super.builtin((receiver, arguments) {
          if (!_readerPrototypeChainIncludes(receiver, _readerStatePrototype._lexicalConstructor['prototype'])) {
            throw const LegacyError('Cannot call a class as a function', name: 'TypeError');
          }
          return _constructReaderFromInitialPrototype((receiver as ScriptReaderProperties).propertyPrototype);
        }, 'FileReader', 0) {
    _own['prototype'] = _Property.data(prototype, writable: false,
        enumerable: false, configurable: false);
    for (final entry in const {'EMPTY': 0, 'LOADING': 1, 'DONE': 2}.entries) {
      _own[entry.key] = _Property.data(entry.value);
    }
  }
  @override
  ScriptReaderFailure constructWithArguments(List<dynamic> arguments) =>
      _constructReaderFromInitialPrototype(this['prototype'] as ScriptReaderProperties);
  @override
  void operator []=(String key, dynamic value) {
    if (key == 'prototype') {
      throw const LegacyError("Cannot assign to read-only property 'prototype'", name: 'TypeError');
    }
    super[key] = value;
  }
}

/// Actual shared storage for the three own accessors on FileReader.prototype.
/// Other Reader/EventTarget prototype members remain explicitly untranslated.
class _ReaderStatePrototype extends ScriptReaderProperties {
  late final _ReaderFileReaderConstructor _lexicalConstructor;
  @override
  ScriptReaderProperties get propertyPrototype => _readerAttributePrototype;
  _ReaderStatePrototype() {
    _lexicalConstructor = _ReaderFileReaderConstructor(this);
    _own['constructor'] = _Property.data(_lexicalConstructor, enumerable: false);
    for (final method in ['_reset', '_setReadyState']) {
      _own[method] = _Property.data(ScriptReaderFunction((receiver, arguments) {
        return method == '_reset' ? _resetReader(receiver)
            : _setReaderReadyState(receiver, arguments.isEmpty ? legacyUndefined : arguments[0]);
      }), enumerable: false);
    }
    for (final method in ['readAsArrayBuffer', 'readAsDataURL', 'readAsText', 'abort']) {
      _own[method] = _Property.data(ScriptReaderFunction((receiver, arguments) {
        if (method == 'abort') return _abortReader(receiver);
        final value = arguments.isEmpty ? null : arguments[0];
        final encoding = arguments.length < 2 || arguments[1] is LegacyUndefined
            ? 'UTF-8' : arguments[1];
        _readReader(receiver, value, method, encoding);
        return legacyUndefined;
      }), enumerable: false);
    }
    for (final key in ['readyState', 'error', 'result']) {
      final slot = '_$key';
      final getter = ScriptReaderFunction((receiver, arguments) =>
          legacyProperty(legacyNullish(receiver) ? _readerModuleGlobal : receiver, slot));
      _own[key] = _Property.accessor(getter, null, enumerable: false);
    }
  }
}

final _readerEventPrototype = _ReaderEventPrototype();
class _ReaderEventPrototype extends ScriptReaderProperties {
  late final _ReaderEventConstructor _lexicalConstructor;
  @override
  ScriptReaderProperties get propertyPrototype => _readerObjectPrototype;
  _ReaderEventPrototype() {
    for (final method in ['composedPath', 'stopPropagation',
      'stopImmediatePropagation', 'preventDefault', 'initEvent']) {
      _own[method] = _Property.data(ScriptReaderFunction((receiver, arguments) {
        if (method == 'initEvent') return legacyUndefined;
        return switch (method) {
          'composedPath' => _requireReaderEventData(receiver, 'currentTarget').composedPath(),
          'stopPropagation' => _requireReaderEventData(receiver, 'stopped', write: true).stopPropagation(),
          'stopImmediatePropagation' => _requireReaderEventData(receiver, 'stopped', write: true).stopImmediatePropagation(),
          _ => _requireReaderEventData(receiver, 'passiveListener').preventDefault(),
        };
      }));
    }
    _own['type'] = _Property.accessor(ScriptReaderFunction((receiver, arguments) {
      final data = _readerEventDataOrNull(receiver);
      if (data == null) {
        debugPrint("'this' is expected an Event object, but got ${_readerErrorStringValue(receiver)}");
        throw const LegacyError("Cannot read property 'event' of undefined", name: 'TypeError');
      }
      return legacyProperty(data._source, 'type');
    }), null);
    for (final key in ['target', 'currentTarget', 'eventPhase']) {
      _own[key] = _Property.accessor(ScriptReaderFunction((receiver, arguments) {
        final data = _readerEventDataOrNull(receiver);
      if (data == null) {
          debugPrint("'this' is expected an Event object, but got ${_readerErrorStringValue(receiver)}");
          final slot = key == 'target' ? 'eventTarget' : key;
          throw LegacyError("Cannot read property '$slot' of undefined", name: 'TypeError');
        }
        return switch (key) {
          'target' => data.target,
          'currentTarget' => data._currentTarget,
          _ => data._eventPhase,
        };
      }), null);
    }
    for (final key in ['bubbles', 'cancelable', 'defaultPrevented', 'timeStamp']) {
      _own[key] = _Property.accessor(ScriptReaderFunction((receiver, arguments) {
        final data = _readerEventDataOrNull(receiver);
      if (data == null) {
          debugPrint("'this' is expected an Event object, but got ${_readerErrorStringValue(receiver)}");
          final slot = key == 'defaultPrevented' ? 'canceled'
              : key == 'timeStamp' ? 'timeStamp' : 'event';
          throw LegacyError("Cannot read property '$slot' of undefined", name: 'TypeError');
        }
        return switch (key) {
          'defaultPrevented' => data._canceled,
          'timeStamp' => data.timeStamp,
          _ => legacyTruthy(legacyProperty(data._source, key)),
        };
      }), null);
    }
    for (final entry in const {'NONE': 0, 'CAPTURING_PHASE': 1,
      'AT_TARGET': 2, 'BUBBLING_PHASE': 3}.entries) {
      _own[entry.key] = _Property.accessor(
          ScriptReaderFunction((receiver, arguments) => entry.value), null);
    }
    for (final key in ['composed', 'srcElement', 'cancelBubble', 'returnValue']) {
      _own[key] = _Property.accessor(ScriptReaderFunction((receiver, arguments) {
        final event = _requireReaderEventData(receiver, key == 'composed' ? 'event'
            : key == 'srcElement' ? 'eventTarget' : key == 'cancelBubble' ? 'stopped' : 'canceled');
        return switch (key) {
          'composed' => legacyTruthy(legacyProperty(event._source, key)),
          'srcElement' => event.target,
          'cancelBubble' => event._stopped,
          _ => !event._canceled,
        };
      }), key == 'composed' || key == 'srcElement' ? null
          : ScriptReaderFunction((receiver, arguments) {
        final value = arguments.isEmpty ? legacyUndefined : arguments[0];
        if (key == 'cancelBubble') {
          if (!legacyTruthy(value)) return legacyUndefined;
          final event = _requireReaderEventData(receiver, 'stopped', write: true);
          event._stopped = true;
          if (legacyProperty(event._source, 'cancelBubble') is bool) {
            event._source['cancelBubble'] = true;
          }
        } else if (!legacyTruthy(value)) {
          _requireReaderEventData(receiver, 'passiveListener').preventDefault();
        }
        return legacyUndefined;
      }));
    }
    final properties = Map<String, _Property>.of(_own);
    _own..clear()..addEntries(const ['type', 'target', 'currentTarget',
      'composedPath', 'NONE', 'CAPTURING_PHASE', 'AT_TARGET', 'BUBBLING_PHASE',
      'eventPhase', 'stopPropagation', 'stopImmediatePropagation', 'bubbles',
      'cancelable', 'preventDefault', 'defaultPrevented', 'composed',
      'timeStamp', 'srcElement', 'cancelBubble', 'returnValue', 'initEvent']
        .map((key) => MapEntry(key, properties[key]!)));
    _lexicalConstructor = _ReaderEventConstructor(this);
    _own['constructor'] = _Property.data(_lexicalConstructor, enumerable: false);
  }
}

/// Shared listener state for constructed base/custom targets and Readers.
final _readerTargetStates = Expando<_ReaderTargetData>('Reader Target private listener state');
void _initializeReaderTarget(ScriptReaderProperties receiver) {
  _readerTargetStates[receiver] = _ReaderTargetData();
}

bool _readerPrototypeChainIncludes(dynamic receiver, dynamic prototype) {
  if (receiver is! ScriptReaderProperties || prototype is! ScriptReaderProperties) return false;
  for (var parent = receiver.propertyPrototype; parent != null; parent = parent.propertyPrototype) {
    if (identical(parent, prototype)) return true;
  }
  return false;
}

class _ReaderTargetData {
  Map<dynamic, _Listener> _listeners = <dynamic, _Listener>{};

  dynamic _attributeListener(dynamic type) {
    var node = _listeners[type];
    while (node != null) {
      if (node.kind == 3) return node.callback;
      node = node.next;
    }
    return null;
  }

  void _setAttributeListener(dynamic type, dynamic value) {
    _Listener? previous;
    var node = _listeners[type];
    while (node != null) {
      if (node.kind == 3) { _removeNode(type, previous, node); }
      else { previous = node; }
      node = node.next;
    }
    if (value is Function || value is Map || value is LegacyPropertyObject) {
      final added = _Listener(value, 3, false, false);
      if (previous == null) { _listeners[type] = added; }
      else { previous.next = added; }
    }
  }

  bool _option(dynamic options, String key) => options is Map || options is LegacyPropertyObject
      ? legacyTruthy(legacyProperty(options, key)) : key == 'capture' && legacyTruthy(options);
  LegacyUndefined addEventListener(dynamic type, dynamic callback, [dynamic options = false]) {
    if (callback == null || callback is LegacyUndefined) return legacyUndefined;
    if (callback is! Function && callback is! Map && callback is! LegacyPropertyObject) {
      throw const LegacyError("'listener' should be a function or an object.", name: 'TypeError');
    }
    final kind = _option(options, 'capture') ? 1 : 2;
    final added = _Listener(callback, kind, _option(options, 'passive'), _option(options, 'once'));
    var node = _listeners[type];
    if (node == null) { _listeners[type] = added; return legacyUndefined; }
    while (true) {
      if (node!.callback == callback && node.kind == kind) return legacyUndefined;
      if (node.next == null) { node.next = added; return legacyUndefined; }
      node = node.next;
    }
  }
  void _removeNode(dynamic type, _Listener? previous, _Listener node,
      [Map<dynamic, _Listener>? dispatchListeners]) {
    final listeners = dispatchListeners ?? _listeners;
    if (previous != null) { previous.next = node.next; }
    else if (node.next != null) { listeners[type] = node.next!; }
    else { listeners.remove(type); }
  }
  LegacyUndefined removeEventListener(dynamic type, dynamic callback, [dynamic options = false]) {
    final kind = _option(options, 'capture') ? 1 : 2;
    _Listener? previous;
    var node = _listeners[type];
    while (node != null) {
      if (node.callback == callback && node.kind == kind) {
        _removeNode(type, previous, node); return legacyUndefined;
      }
      previous = node; node = node.next;
    }
    return legacyUndefined;
  }
  bool dispatchEvent(ScriptReaderProperties receiver, dynamic source) {
    if (legacyNullish(source) || legacyProperty(source, 'type') is! String) {
      throw const LegacyError('"event.type" should be a string.', name: 'TypeError');
    }
    final type = legacyProperty(source, 'type');
    final listeners = _listeners;
    var node = listeners[type];
    if (node == null) return true;
    final event = _wrapReaderEvent(receiver, source);
    _Listener? previous;
    while (node != null) {
      if (node.once) { _removeNode(type, previous, node, listeners); }
      else { previous = node; }
      event._passive = node.passive;
      final callback = node.callback;
      if (_readerCallable(callback)) {
        try { _callReaderFunction(callback, receiver, [event]); }
        catch (error) { debugPrint(error.toString()); }
      } else if (node.kind != 3) {
        final handle = legacyProperty(callback, 'handleEvent');
        if (_readerCallable(handle)) {
          _callReaderFunction(legacyProperty(callback, 'handleEvent'), callback, [event]);
        }
      }
      if (event._immediateStopped) break;
      node = node.next;
    }
    event._passive = false;
    event._eventPhase = 0;
    event._currentTarget = null;
    return !event._canceled;
  }
}


class ScriptReaderEventTarget extends ScriptReaderProperties {
  ScriptReaderEventTarget._uninitialized(this._targetPrototype);
  ScriptReaderEventTarget._(this._targetPrototype) {
    _initializeReaderTarget(this);
  }
  final ScriptReaderProperties _targetPrototype;
  @override
  dynamic get propertyPrototype => _targetPrototype;
}

/// The pinned RN Reader, not the browser loading/progress state machine.
/// Starting another read clears only _aborted. A prior error/result persists
/// until abort/reset, and pending native reads are not canceled or versioned.
ScriptReaderFailure _constructReaderFromInitialPrototype(ScriptReaderProperties initialPrototype) {
  final newTarget = initialPrototype['constructor'];
  if (newTarget is! ScriptReaderFunction || !newTarget.isConstructible) {
    throw const LegacyError('newTarget is not constructible', name: 'TypeError');
  }
  final prototype = newTarget['prototype'];
  final allocated = prototype is ScriptReaderProperties ? prototype : _readerObjectPrototype;
  final reader = ScriptReaderFailure._uninitialized(allocated);
  _invokeReaderTargetConstructor(reader, const [], true);
  reader._initializeOwnFields();
  return reader;
}

class ScriptReaderFailure extends ScriptReaderEventTarget {
  @override
  dynamic get propertyPrototype => _effectivePrototype(_targetPrototype);
  factory ScriptReaderFailure() => _constructReaderFromInitialPrototype(_readerStatePrototype);
  ScriptReaderFailure._uninitialized(ScriptReaderProperties prototype) : super._uninitialized(prototype);
  void _initializeOwnFields() {
    for (final entry in {'EMPTY': 0, 'LOADING': 1, 'DONE': 2, '_aborted': false}.entries) {
      _own[entry.key] = _Property.data(entry.value);
    }
    _callReaderFunction(this['_reset'], this, const []);
  }
  static const _events = {'abort', 'error', 'load', 'loadstart', 'loadend', 'progress'};
  dynamic get result => this['_result'];

}

void _writeReaderSlot(dynamic receiver, String key, dynamic value) {
  if (receiver is ScriptReaderProperties) {
    receiver._assignProperty(key, value, strict: false);
  } else {
    receiver[key] = value;
  }
}
LegacyUndefined _resetReader(dynamic receiver) {
  _writeReaderSlot(receiver, '_readyState', 0);
  _writeReaderSlot(receiver, '_error', null);
  _writeReaderSlot(receiver, '_result', null);
  return legacyUndefined;
}
LegacyUndefined _setReaderReadyState(dynamic receiver, dynamic state) {
  _writeReaderSlot(receiver, '_readyState', state);
  _callReaderFunction(legacyProperty(receiver, 'dispatchEvent'), receiver, [{'type': 'readystatechange'}]);
  if (state == 2) {
    final type = legacyTruthy(legacyProperty(receiver, '_aborted')) ? 'abort'
        : legacyTruthy(legacyProperty(receiver, '_error')) ? 'error' : 'load';
    _callReaderFunction(legacyProperty(receiver, 'dispatchEvent'), receiver, [{'type': type}]);
    _callReaderFunction(legacyProperty(receiver, 'dispatchEvent'), receiver, [{'type': 'loadend'}]);
  }
  return legacyUndefined;
}
LegacyUndefined _abortReader(dynamic receiver) {
  _writeReaderSlot(receiver, '_aborted', true);
  if (legacyProperty(receiver, '_readyState') != 0 && legacyProperty(receiver, '_readyState') != 2) {
    _callReaderFunction(legacyProperty(receiver, '_reset'), receiver, const []);
    _callReaderFunction(legacyProperty(receiver, '_setReadyState'), receiver, [2]);
  }
  _callReaderFunction(legacyProperty(receiver, '_reset'), receiver, const []);
  return legacyUndefined;
}
void _readReader(dynamic receiver, dynamic value, String method, [dynamic encoding = 'UTF-8']) {
  _writeReaderSlot(receiver, '_aborted', false);
  if (legacyNullish(value)) {
    throw LegacyError("Failed to execute '$method' on 'FileReader': parameter 1 is not of type 'Blob'", name: 'TypeError');
  }
  final readStack = StackTrace.current;
  final Future<String> pending;
  if (value is ScriptBlob) {
    pending = method == 'readAsText'
        ? value.readAsText(encoding as String?) : value.readAsDataURL();
  } else {
    final data = legacyProperty(value, 'data');
    const channel = MethodChannel('com.muselo.app/scriptNetworking',
        StandardMethodCodec());
    pending = method == 'readAsText'
        ? channel.invokeMethod<String>('readAsText', [data, encoding])
            .then((text) => text!.substring(1))
        : channel.invokeMethod<String>('readAsDataURL', [data])
            .then((text) => text!);
  }
  unawaited(pending.then<void>((value) {
    if (legacyTruthy(legacyProperty(receiver, '_aborted'))) return;
    _writeReaderSlot(receiver, '_result', method == 'readAsArrayBuffer'
        ? base64Decode(value.split(',')[1]).buffer : value);
    _callReaderFunction(legacyProperty(receiver, '_setReadyState'), receiver, [2]);
  }, onError: (Object failure) {
    if (legacyTruthy(legacyProperty(receiver, '_aborted'))) return;
    _writeReaderSlot(receiver, '_error', failure is PlatformException ? ScriptReaderNativeError(failure, readStack) : failure);
    _callReaderFunction(legacyProperty(receiver, '_setReadyState'), receiver, [2]);
  }));
}

/// EventTarget-shim's dispatched wrapper; no DOM tree, capture traversal or
/// browser progress behavior is introduced. It retains its Reader after dispatch.
class _ReaderEventData {
  _ReaderEventData(this.target, this._source, this.timeStamp) : _currentTarget = target;
  final dynamic target, _source, timeStamp;
  dynamic _currentTarget;
  int _eventPhase = 2;
  bool _canceled = false, _stopped = false, _immediateStopped = false, _passive = false;
  void _forward(String method) {
    final callback = legacyProperty(_source, method);
    if (_readerCallable(callback)) {
      _callReaderFunction(legacyProperty(_source, method), _source, const []);
    }
  }
  LegacyUndefined stopPropagation() { _stopped = true; _forward('stopPropagation'); return legacyUndefined; }
  LegacyUndefined stopImmediatePropagation() {
    _stopped = true; _immediateStopped = true;
    _forward('stopImmediatePropagation');
    return legacyUndefined;
  }
  LegacyUndefined preventDefault() {
    if (_passive) { debugPrint('Unable to preventDefault inside passive event listener invocation.'); return legacyUndefined; }
    if (!legacyTruthy(legacyProperty(_source, 'cancelable'))) return legacyUndefined;
    _canceled = true;
    _forward('preventDefault');
    return legacyUndefined;
  }
  List<dynamic> composedPath() => _currentTarget == null ? [] : [_currentTarget!];
}

final _readerEventStates = Expando<_ReaderEventData>('Reader Event private data');
_ReaderEventData? _readerEventDataOrNull(dynamic receiver) =>
    receiver is ScriptReaderProperties ? _readerEventStates[receiver] : null;
_ReaderEventData _requireReaderEventData(dynamic receiver, String slot, {bool write = false}) {
  final data = _readerEventDataOrNull(receiver);
  if (data != null) return data;
  debugPrint("'this' is expected an Event object, but got ${_readerErrorStringValue(receiver)}");
  throw LegacyError("Cannot ${write ? 'set' : 'read'} property '$slot' of undefined", name: 'TypeError');
}

Map<String, dynamic> _readerEventRedirectDescriptor(String key) => {
      'get': ScriptReaderFunction((self, arguments) =>
          legacyProperty(_requireReaderEventData(self, 'event')._source, key)),
      'set': ScriptReaderFunction((self, arguments) {
        final eventSource = _requireReaderEventData(self, 'event')._source;
        final value = arguments.isEmpty ? legacyUndefined : arguments[0];
        if (eventSource is Map) {
          eventSource[key] = value;
        } else if (eventSource is List) {
          final index = int.tryParse(key);
          if (index != null && index >= 0 && index < eventSource.length) {
            eventSource[index] = value;
          } else {
            (legacyArrayNamedProperties[eventSource] ??= <String, dynamic>{})[key] = value;
          }
        } else {
          throw LegacyError("Cannot assign to read-only property '$key'", name: 'TypeError');
        }
        return legacyUndefined;
      }),
      'enumerable': true, 'configurable': true,
    };

LegacyUndefined _initializeReaderEvent(dynamic receiver, dynamic target, dynamic source) {
  if (legacyNullish(source)) {
    throw LegacyError("Cannot read property 'timeStamp' of ${source == null ? 'null' : 'undefined'}", name: 'TypeError');
  }
  final stamp = legacyProperty(source, 'timeStamp');
  final time = legacyTruthy(stamp) ? stamp : DateTime.now().millisecondsSinceEpoch;
  if (receiver is! ScriptReaderProperties) {
    throw const LegacyError('WeakMap key must be an Object', name: 'TypeError');
  }
  _readerEventStates[receiver] = _ReaderEventData(target, source, time);
  final trusted = receiver._own['isTrusted'];
  if (trusted != null && !trusted.accessor && !trusted.configurable &&
      trusted.enumerable && !trusted.writable && !_sameValue(trusted.value, false)) {
    throw const LegacyError('property is not writable', name: 'TypeError');
  }
  receiver.defineProperty('isTrusted', {'value': false, 'enumerable': true});
  final Iterable<String> keys = source is Map ? source.keys.cast<String>().toList()
      : source is List || source is String ? [for (var i = 0; i < source.length; i++) '$i'] : const [];
  for (final key in keys) {
    if (receiver.getPropertyOwner(key) != null || receiver.inheritedProperty(key) is! LegacyUndefined) continue;
    receiver.defineProperty(key, _readerEventRedirectDescriptor(key));
  }
  return legacyUndefined;
}

final _readerEventWrappers = Expando<ScriptReaderFunction>('Reader source prototype wrapper');

ScriptReaderFunction _getReaderEventWrapper(ScriptReaderProperties? sourcePrototype) {
  if (sourcePrototype == null || identical(sourcePrototype, _readerObjectPrototype)) {
    return _readerEventPrototype._lexicalConstructor;
  }
  final cached = _readerEventWrappers[sourcePrototype];
  if (cached != null) return cached;
  final base = _getReaderEventWrapper(sourcePrototype.propertyPrototype);
  final keys = sourcePrototype.keys.toList();
  if (keys.isEmpty) {
    _readerEventWrappers[sourcePrototype] = base;
    return base;
  }
  final parentPrototype = base['prototype'] as ScriptReaderProperties;
  final prototype = ScriptReaderObject(const {}, parentPrototype);
  final constructor = _ReaderWrappedEventConstructor(base, prototype);
  prototype.defineProperty('constructor', {
    'value': constructor, 'configurable': true, 'writable': true,
  });
  for (final key in keys) {
    if (parentPrototype.getPropertyOwner(key) != null) continue;
    final descriptor = sourcePrototype.getOwnPropertyDescriptor(key)!;
    if (descriptor.containsKey('value') && _readerCallable(descriptor['value'])) {
      prototype.defineProperty(key, {
        'value': ScriptReaderFunction((receiver, arguments) {
          final source = _requireReaderEventData(receiver, 'event')._source;
          return _callReaderFunction(legacyProperty(source, key), source, arguments);
        }),
        'enumerable': true, 'configurable': true, 'writable': false,
      });
    } else {
      prototype.defineProperty(key, _readerEventRedirectDescriptor(key));
    }
  }
  _readerEventWrappers[sourcePrototype] = constructor;
  return constructor;
}

ScriptReaderErrorEvent _wrapReaderEvent(ScriptReaderProperties target, dynamic source) {
  final prototype = source is ScriptReaderProperties
      ? source.propertyPrototype as ScriptReaderProperties? : _readerObjectPrototype;
  final constructor = _getReaderEventWrapper(prototype);
  return _withReaderInvocation(constructor,
      () => constructor.constructWithArguments([target, source])) as ScriptReaderErrorEvent;
}

class _ReaderWrappedEventConstructor extends ScriptReaderFunction {
  _ReaderWrappedEventConstructor(ScriptReaderFunction base, ScriptReaderProperties prototype)
      : super.builtin((receiver, arguments) => _callReaderFunction(base, receiver, [
          arguments.isEmpty ? legacyUndefined : arguments[0],
          arguments.length < 2 ? legacyUndefined : arguments[1],
        ]), 'CustomEvent', 2) {
    _own['prototype'] = _Property.data(prototype, enumerable: false, configurable: false);
  }
  @override
  bool get isConstructible => true;
  @override
  ScriptReaderErrorEvent constructWithArguments(List<dynamic> arguments) {
    final prototype = this['prototype'];
    final event = ScriptReaderErrorEvent._uninitialized(
        prototype is ScriptReaderProperties ? prototype : _readerObjectPrototype);
    _callReaderFunction(this, event, arguments);
    return event;
  }
}

class _ReaderEventConstructor extends ScriptReaderFunction {
  @override
  bool get isConstructible => true;
  _ReaderEventConstructor(ScriptReaderProperties prototype)
      : super.builtin((receiver, arguments) => _initializeReaderEvent(receiver,
          arguments.isEmpty ? legacyUndefined : arguments[0],
          arguments.length < 2 ? legacyUndefined : arguments[1]), 'Event', 2) {
    _own['prototype'] = _Property.data(prototype, enumerable: false, configurable: false);
  }
  @override
  ScriptReaderErrorEvent constructWithArguments(List<dynamic> arguments) {
    final prototype = this['prototype'];
    return ScriptReaderErrorEvent._(arguments.isEmpty ? legacyUndefined : arguments[0],
        arguments.length < 2 ? legacyUndefined : arguments[1],
        prototype: prototype is ScriptReaderProperties ? prototype : _readerObjectPrototype);
  }
}

class ScriptReaderErrorEvent extends ScriptReaderProperties {
  final ScriptReaderProperties _allocatedPrototype;
  ScriptReaderErrorEvent._uninitialized(this._allocatedPrototype);
  @override
  ScriptReaderProperties? get propertyPrototype => _effectivePrototype(_allocatedPrototype);
  ScriptReaderErrorEvent._(dynamic target, dynamic source, {ScriptReaderProperties? prototype})
      : _allocatedPrototype = prototype ?? _readerEventPrototype {
    _initializeReaderEvent(this, target, source);
  }
  _ReaderEventData get _data => _readerEventStates[this]!;
  set _currentTarget(dynamic value) => _data._currentTarget = value;
  set _eventPhase(int value) => _data._eventPhase = value;
  bool get _immediateStopped => _data._immediateStopped;
  set _passive(bool value) => _data._passive = value;
  bool get _canceled => _data._canceled;
}
