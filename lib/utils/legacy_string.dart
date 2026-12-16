import '../config/legacy_values.dart'
    show legacyNumberString, legacyNumber, legacyPrimitiveEqual;
import 'legacy_undefined.dart';

/// Number(value) for ordinary JSON values, including array/object coercion.
num legacyJsonNumber(dynamic value) =>
    legacyNumber(value is List || value is Map ? legacyString(value) : value);

/// Loose equality for JSON values; objects only compare by identity to objects.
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

/// decodeURIComponent preserves literal Unicode and a leading decoded BOM.
String legacyDecodeURIComponent(String value) {
  if (RegExp(r'%(?![0-9a-fA-F]{2})').hasMatch(value)) {
    throw const FormatException('Malformed URI component');
  }
  return value.replaceAllMapped(RegExp(r'(?:%[0-9a-fA-F]{2})+'), (match) {
    return Uri.decodeComponent('x${match.group(0)}').substring(1);
  });
}

/// JavaScript string conversion for JSON values used by URLs and forms.
/// This does not execute custom toString/valueOf methods.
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

/// Original Object.entries(form) then encodeURIComponent(key/value).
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
