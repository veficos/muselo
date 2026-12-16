import 'dart:convert';
import 'dart:typed_data';

import '../../../config/legacy_values.dart'
    show legacyNumberString, legacyParseInt;
import '../../legacy_string.dart' show legacyJsonNumber;

/// JS `parseInt`，失败返回 null（NaN）
int? jsParseInt(dynamic v, [int radix = 10]) {
  if (v == null) return null;
  if (v is num && radix == 10) return v.isFinite ? v.truncate() : null;
  final s = v.toString().trim();
  final digits = radix == 8 ? '[0-7]' : r'\d';
  final m = RegExp('^([+-]?)($digits+)').firstMatch(s);
  if (m == null) return null;
  final n = int.tryParse(m.group(2)!, radix: radix);
  if (n == null) return null;
  return m.group(1) == '-' ? -n : n;
}

/// JS 数值转字符串（整数值的 double 不带 `.0`）
String jsNumStr(num n) => legacyNumberString(n);

/// JS division stays binary64, including values beyond Dart's int range.
num jsDiv(num a, num b) => a.toDouble() / b.toDouble();

/// 各源内部的 formatPlayCount（`return num` 时原样返回）
dynamic jsFormatPlayCount(dynamic num) {
  final n = legacyJsonNumber(num);
  if (n > 100000000)
    return '${jsNumStr(jsDiv(legacyParseInt(legacyNumberString(n / 10000000)), 10))}亿';
  if (n > 10000)
    return '${jsNumStr(jsDiv(legacyParseInt(legacyNumberString(n / 1000)), 10))}万';
  return num;
}

/// 与 Node `Buffer.from(str, 'base64')` 一致的宽松 base64 解码
Uint8List nodeBase64Decode(String str) {
  var s = str.replaceAll('-', '+').replaceAll('_', '/');
  final eq = s.indexOf('=');
  if (eq > -1) s = s.substring(0, eq);
  s = s.replaceAll(RegExp(r'[^A-Za-z0-9+/]'), '');
  if (s.length % 4 == 1) s = s.substring(0, s.length - 1);
  return base64.decode(base64.normalize(s));
}
