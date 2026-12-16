import '../../utils/legacy_undefined.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/legacy_string.dart'
    show legacyJsonNumber, legacyJsonEqual, legacyString;

class SearchUndefined extends LegacyUndefined {
  const SearchUndefined();
  @override
  String toString() => 'undefined';
}

const searchUndefined = SearchUndefined();
dynamic searchRead(Map value, String key) =>
    value.containsKey(key) ? value[key] : searchUndefined;
bool searchTruthy(dynamic value) =>
    value is! LegacyUndefined && legacyTruthy(value);
num searchNumber(dynamic value) =>
    value is LegacyUndefined ? double.nan : legacyJsonNumber(value);
bool searchEqual(dynamic value, num page) =>
    value is! LegacyUndefined && legacyJsonEqual(value, page);
String searchString(dynamic value) =>
    value is LegacyUndefined ? 'undefined' : legacyString(value);

/// Math.max converts every argument, including values after a NaN argument.
num searchMax(Iterable<dynamic> values) {
  num result = double.negativeInfinity;
  for (final value in values) {
    final number = searchNumber(value);
    if (number.isNaN || result.isNaN) {
      result = double.nan;
    } else if (number > result ||
        (number == 0 && result == 0 && !number.isNegative)) {
      result = number;
    }
  }
  return result;
}
