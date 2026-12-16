import '../../legacy_undefined.dart';
import '../../legacy_string.dart'
    show legacyJsonNumber, legacyJsonEqual, legacyString;
import '../../../config/legacy_values.dart' show legacyTruthy;

class WyUndefined extends LegacyUndefined {
  const WyUndefined();
}

const wyMissing = WyUndefined();
bool wyNullish(dynamic value) => value == null || value is WyUndefined;
dynamic wyOutput(dynamic value) => value is WyUndefined ? null : value;
bool wyTruthy(dynamic value) => value is! WyUndefined && legacyTruthy(value);
String wyString(dynamic value) =>
    value is WyUndefined ? 'undefined' : legacyString(value);
num wyNumber(dynamic value) =>
    value is WyUndefined ? double.nan : legacyJsonNumber(value);
bool wyEqual(dynamic a, dynamic b) => a is WyUndefined || b is WyUndefined
    ? wyNullish(a) && wyNullish(b)
    : legacyJsonEqual(a, b);
bool wyStrict(dynamic a, dynamic b) => a == b;
dynamic wyRead(dynamic value, String key) {
  if (wyNullish(value)) throw ArgumentError('Cannot read property $key');
  if (value is Map) return value.containsKey(key) ? value[key] : wyMissing;
  if (value is List || value is String) {
    if (key == 'length') return value.length;
    final i = int.tryParse(key);
    if (i != null && i >= 0 && '$i' == key && i < value.length) return value[i];
  }
  return wyMissing;
}

dynamic wyOptional(dynamic value, String key) =>
    wyNullish(value) ? wyMissing : wyRead(value, key);
dynamic wyCoalesce(dynamic value, dynamic fallback) =>
    wyNullish(value) ? fallback : value;
String wyJoin(List values, [String separator = ',']) =>
    values.map((v) => wyNullish(v) ? '' : wyString(v)).join(separator);
String wySinger(dynamic singers, {bool optional = false}) {
  if (optional && wyNullish(singers)) return '';
  return wyJoin((singers as List).map((s) => wyRead(s, 'name')).toList(), '、');
}
