import 'legacy_string.dart';

/// 等价于 JS `Array.splice(start, 1)`：支持负下标，并按 JS 规则把 [start] 转成数字（NaN 视为 0）。越界时不删除。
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
