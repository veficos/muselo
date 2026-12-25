import '../../utils/legacy_undefined.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/legacy_string.dart'
    show legacyJsonNumber, legacyString;

// 搜索结果沿用 JS 的取值语义：缺失字段读出 undefined，数值转换与 Math.max 的行为与 JS 一致，
// 以保证分页、总数等计算结果与原实现相同。

/// 搜索结果中缺失字段的占位值，toString 为 'undefined'。
class SearchUndefined extends LegacyUndefined {
  const SearchUndefined();
  @override
  String toString() => 'undefined';
}

const searchUndefined = SearchUndefined();
/// 读取字段；键不存在时返回 [searchUndefined]（存在但值为 null 时返回 null）。
dynamic searchRead(Map value, String key) =>
    value.containsKey(key) ? value[key] : searchUndefined;
bool searchTruthy(dynamic value) =>
    value is! LegacyUndefined && legacyTruthy(value);
/// 按 JS Number() 语义转数字，undefined 为 NaN。
num searchNumber(dynamic value) =>
    value is LegacyUndefined ? double.nan : legacyJsonNumber(value);
String searchString(dynamic value) =>
    value is LegacyUndefined ? 'undefined' : legacyString(value);

/// 模拟 JS Math.max：每个参数都会被转换（NaN 之后的也不跳过），任一为 NaN 则结果为 NaN，+0 优先于 -0；
/// 空参数返回 -Infinity。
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
