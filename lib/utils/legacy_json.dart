import 'dart:collection';
import 'dart:convert';

import '../config/legacy_values.dart' show legacyNumberString;
import 'legacy_undefined.dart';

final _negativeZeroToken = RegExp(
  r'"(?:[^"\\]|\\[\s\S])*"|-0(?=[\x20\t\r\n,\]}]|$)',
);

/// JSON.parse numbers have binary64 precision, including integer tokens.
/// Keep ordinary Dart ints for existing list indices and native channel calls.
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

int? _arrayIndex(String key) {
  if (!RegExp(r'^(?:0|[1-9][0-9]{0,9})$').hasMatch(key)) return null;
  final value = int.parse(key);
  return value < 4294967295 ? value : null;
}

/// JSON.stringify for the app's plain JSON maps/lists and primitive values.
/// Number spelling, nonfinite values and integer property order are observable
/// in backup files, signed request bodies and third-party source requests.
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
