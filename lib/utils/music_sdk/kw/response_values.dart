import '../../../config/legacy_values.dart' show legacyParseInt, legacyTruthy;
import '../../legacy_string.dart' show legacyJsonNumber, legacyString;

const kwMissing = _Missing();

class _Missing {
  const _Missing();
}

dynamic kwRead(dynamic object, String key) {
  if (object == null || identical(object, kwMissing)) {
    throw ArgumentError('Cannot read property $key');
  }
  if (object is Map) return object.containsKey(key) ? object[key] : kwMissing;
  if (object is List || object is String) {
    if (key == 'length') return object.length;
    final index = int.tryParse(key);
    if (index != null && index >= 0 && index < object.length) {
      return object[index];
    }
  }
  return kwMissing;
}

dynamic kwOutput(dynamic value) => identical(value, kwMissing) ? null : value;
bool kwTruthy(dynamic value) =>
    !identical(value, kwMissing) && legacyTruthy(value);
String kwString(dynamic value) =>
    identical(value, kwMissing) ? 'undefined' : legacyString(value);
num kwNumber(dynamic value) =>
    identical(value, kwMissing) ? double.nan : legacyJsonNumber(value);
num kwParseInt(dynamic value) => legacyParseInt(kwString(value));
