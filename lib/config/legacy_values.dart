import '../utils/legacy_undefined.dart';

final _whitespace = RegExp(
  r'^[\u0009-\u000D\u0020\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]+|[\u0009-\u000D\u0020\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]+$',
);
String legacyTrim(String value) => value.replaceAll(_whitespace, '');

bool legacyTruthy(dynamic value) =>
    value is! LegacyUndefined &&
    value != null &&
    value != false &&
    value != '' &&
    !(value is num && (value == 0 || value.isNaN));

/// Android Bundle.getBoolean returns its fallback for null and non-Boolean
/// values. This differs from JavaScript truthiness and from direct RN booleans.
bool legacyBundleBoolean(dynamic value, [bool fallback = false]) =>
    value is bool ? value : fallback;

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

bool legacyPrimitiveEqual(dynamic a, dynamic b) {
  if (legacyNullish(a) || legacyNullish(b)) return legacyNullish(a) && legacyNullish(b);
  if (a is bool) return legacyPrimitiveEqual(a ? 1 : 0, b);
  if (b is bool) return legacyPrimitiveEqual(a, b ? 1 : 0);
  if (a is num && b is String) return a == legacyNumber(b);
  if (b is num && a is String) return legacyNumber(a) == b;
  return a == b;
}

/// Original parseInt accepts decimal prefixes and signed hexadecimal strings.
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

/// Decimal digits already accepted by the original position input's regex.
/// RN 0.73.11 Hermes accumulates decimal parseInt digits in binary64. Its
/// intermediate rounding differs from parsing a BigInt or Number(string).
double legacyHermesDecimalDigits(String digits) {
  var result = 0.0;
  for (final digit in digits.codeUnits) {
    result *= 10;
    result += digit - 0x30;
  }
  return result;
}

/// Shortest binary64 text using ECMAScript's decimal/exponent thresholds.
/// Dart uses the same thresholds, but retains .0 for integral doubles.
String legacyNumberString(num value) {
  if (value == 0) return '0';
  return value.toDouble().toString().replaceFirst(RegExp(r'\.0(?=e|$)'), '');
}
