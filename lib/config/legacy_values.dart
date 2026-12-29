import '../utils/legacy_undefined.dart';

// 复刻旧版 JavaScript（RN / Hermes）运行时语义的工具函数，用于读取旧数据、迁移设置时保持与原实现完全一致的结果。

/// ECMAScript String.prototype.trim 认定的空白字符集合（含全角空格、BOM 等）。
final _whitespace = RegExp(
  r'^[\u0009-\u000D\u0020\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]+|[\u0009-\u000D\u0020\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]+$',
);
/// 等价于 JS 的 `String.prototype.trim()`。
String legacyTrim(String value) => value.replaceAll(_whitespace, '');

/// 等价于 JS 的真值判断：undefined、null、false、''、0、NaN 为假，其余为真。
bool legacyTruthy(dynamic value) =>
    value is! LegacyUndefined &&
    value != null &&
    value != false &&
    value != '' &&
    !(value is num && (value == 0 || value.isNaN));

/// 复刻 Android `Bundle.getBoolean`：只有真正的布尔值才被采用，null 或非布尔值都返回 [fallback]。
/// 这与 JS 的真值判断以及 RN 直接传递的布尔值都不同。
bool legacyBundleBoolean(dynamic value, [bool fallback = false]) =>
    value is bool ? value : fallback;

/// 等价于 JS 的 `Number(value)`：支持 Infinity、0x / 0b / 0o 前缀，空字符串为 0，undefined 与非法文本为 NaN。
num legacyNumber(dynamic value) {
  if (value is LegacyUndefined) return double.nan;
  if (value == null) return 0;
  if (value is num) return value;
  if (value is bool) return value ? 1 : 0;
  if (value is! String) return double.nan;
  final text = legacyTrim(value);
  if (text.isEmpty) return 0;
  if (text == 'Infinity' || text == '+Infinity') return double.infinity;
  if (text == '-Infinity') return double.negativeInfinity;
  final radixPrefix = RegExp(r'^0([xXbBoO])([0-9a-fA-F]+)$').firstMatch(text);
  if (radixPrefix != null) {
    final radix = switch (radixPrefix.group(1)!.toLowerCase()) {
      'x' => 16,
      'b' => 2,
      _ => 8,
    };
    return BigInt.tryParse(radixPrefix.group(2)!, radix: radix)?.toDouble() ??
        double.nan;
  }
  if (!RegExp(
    r'^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$',
  ).hasMatch(text)) {
    return double.nan;
  }
  return double.tryParse(text) ?? double.nan;
}

/// 等价于 JS 原始值的宽松相等 `==`：null / undefined 互等，布尔先转数字，数字与字符串比较时把字符串转成数字。
bool legacyPrimitiveEqual(dynamic a, dynamic b) {
  if (legacyNullish(a) || legacyNullish(b)) return legacyNullish(a) && legacyNullish(b);
  if (a is bool) return legacyPrimitiveEqual(a ? 1 : 0, b);
  if (b is bool) return legacyPrimitiveEqual(a, b ? 1 : 0);
  if (a is num && b is String) return a == legacyNumber(b);
  if (b is num && a is String) return legacyNumber(a) == b;
  return a == b;
}

/// 复刻原实现的 `parseInt`：接受十进制数字前缀以及带符号的十六进制字符串，无数字时返回 NaN。
num legacyParseInt(String value) {
  var text = legacyTrim(value);
  final negative = text.startsWith('-');
  if (negative || text.startsWith('+')) text = text.substring(1);
  final hex = text.startsWith('0x') || text.startsWith('0X');
  if (hex) text = text.substring(2);
  final match = (hex ? RegExp(r'^[0-9a-fA-F]+') : RegExp(r'^[0-9]+'))
      .firstMatch(text);
  if (match == null) return double.nan;
  final digits = match.group(0)!;
  final result = hex
      ? BigInt.parse(digits, radix: 16).toDouble()
      : legacyHermesDecimalDigits(digits);
  return negative ? -result : result;
}

/// 把十进制数字串转成 double，逐位累加以复现 RN 0.73.11 Hermes 的 `parseInt` 结果。
///
/// Hermes 用 binary64 逐位累加十进制数字，中间舍入与 BigInt 解析或 `Number(string)` 不同，大数时结果会有差异。
/// [digits] 必须是已经通过原输入正则校验的纯数字串。
double legacyHermesDecimalDigits(String digits) {
  var result = 0.0;
  for (final digit in digits.codeUnits) {
    result *= 10;
    result += digit - 0x30;
  }
  return result;
}

/// 按 ECMAScript 的十进制 / 指数阈值输出最短的 binary64 文本。
/// Dart 的阈值相同，但整数值的 double 会保留 `.0`，这里将其去掉（如 `1.0` → `1`）。
String legacyNumberString(num value) {
  if (value == 0) return '0';
  return value.toDouble().toString().replaceFirst(RegExp(r'\.0(?=e|$)'), '');
}
