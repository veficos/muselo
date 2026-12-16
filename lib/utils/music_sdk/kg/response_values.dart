import '../../legacy_undefined.dart';
import '../../common.dart' show formatPlayTime, sizeFormate;
import '../../legacy_string.dart' show legacyJsonNumber, legacyString;

const kgMissing = _Missing();

class _Missing extends LegacyUndefined {
  const _Missing();
}

const _nanKey = _NaNKey();

class _NaNKey {
  const _NaNKey();
}

dynamic kgRead(dynamic object, String key) {
  if (object == null || identical(object, kgMissing)) {
    throw ArgumentError('Cannot read property $key');
  }
  return object is Map && object.containsKey(key) ? object[key] : kgMissing;
}

dynamic kgOutput(dynamic value) => identical(value, kgMissing) ? null : value;
String kgString(dynamic value) =>
    identical(value, kgMissing) ? 'undefined' : legacyString(value);
num kgNumber(dynamic value) =>
    identical(value, kgMissing) ? double.nan : legacyJsonNumber(value);
String kgSize(dynamic value) => sizeFormate(kgOutput(value));
String kgTime(dynamic value) =>
    formatPlayTime(identical(value, kgMissing) ? double.nan : value);

/// Original Audioid + FileHash, followed by Set's SameValueZero comparison.
dynamic kgSearchKey(dynamic id, dynamic hash) {
  dynamic primitive(dynamic v) => v is Map || v is List ? legacyString(v) : v;
  final a = primitive(id), b = primitive(hash);
  if (a is String || b is String) return '${kgString(a)}${kgString(b)}';
  final result = kgNumber(a).toDouble() + kgNumber(b).toDouble();
  return result.isNaN ? _nanKey : result;
}

/// The original search result loop iterates every item's Grp with for-of.
void kgCheckGroup(dynamic value) {
  if (value is! List && value is! String) {
    throw ArgumentError('Group is not iterable');
  }
}
