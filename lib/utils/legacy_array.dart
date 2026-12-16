import 'legacy_string.dart';

/// Array.splice(start, 1), including negative and coerced JSON indexes.
void legacyRemoveAt(List<dynamic> list, dynamic start) {
  final number = legacyJsonNumber(start);
  final int index;
  if (number.isNaN || number == double.negativeInfinity) {
    index = 0;
  } else if (number == double.infinity) {
    index = list.length;
  } else {
    final integer = number.truncate();
    index = (integer < 0 ? list.length + integer : integer).clamp(
      0,
      list.length,
    );
  }
  if (index < list.length) list.removeAt(index);
}
