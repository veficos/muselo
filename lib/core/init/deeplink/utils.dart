import 'package:flutter/services.dart' show PlatformException;
import '../../../lang/i18n.dart';
import '../../../utils/tools.dart';
import '../../../utils/legacy_string.dart';
import '../../../config/legacy_values.dart';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/legacy_type_error.dart';
import '../../../utils/hermes_json_error.dart';
import '../../../utils/legacy_error.dart';
import '../../../utils/legacy_json.dart';

/// JavaScript decodeURIComponent accepts literal Unicode mixed with escapes.
/// Dart's URI decoder expects ASCII input and strips an initial UTF-8 BOM.
/// Hermes raises URIError "Malformed decodeURI input" for every invalid
/// escape or UTF-8 sequence (lib/VM/JSLib/escape.cpp).
String decodeLinkComponent(String value) {
  try {
    return legacyDecodeURIComponent(value);
  } on FormatException {
    throw const LegacyError('Malformed decodeURI input', name: 'URIError');
  } on ArgumentError {
    throw const LegacyError('Malformed decodeURI input', name: 'URIError');
  }
}

/// JSON.parse for link data: Hermes SyntaxError text on invalid input.
dynamic parseLinkJson(String source) {
  final hermesError = hermesJsonParseError(source);
  if (hermesError != null) throw LegacyError(hermesError, name: 'SyntaxError');
  return legacyJsonDecode(source);
}

void errorDialog(String message) {
  tipDialog(message: i18n.t('deep_link__handle_error_tip', {'message': message}), btnText: i18n.t('ok'));
}

/// Explicit link validation errors use JS err.message in the original app.
String linkErrorMessage(Object error) {
  if (error is PlatformException) return error.message ?? 'Error not specified.';
  final text = error.toString();
  return error is Exception && text.startsWith('Exception: ')
      ? text.substring('Exception: '.length)
      : text;
}

const sources = ['kw', 'kg', 'tx', 'wy', 'mg'];
void sourceVerify(dynamic source) {
  if (!sources.contains(source)) throw Exception('Source no match');
}

const qualitys = ['128k', '320k', 'flac', 'flac24bit'];
dynamic linkProperty(dynamic value, String key) {
  if (legacyNullish(value)) {
    throw LegacyTypeError("Cannot read property '$key' of ${legacyString(value)}");
  }
  return legacyProperty(value, key);
}

List<Map<String, dynamic>> qualityFilter(String source, dynamic types) {
  if (legacyNullish(types)) linkProperty(types, 'filter');
  if (types is! List) throw LegacyTypeError('undefined is not a function');
  final selected = types.where((item) => qualitys.contains(linkProperty(item, 'type'))).toList();
  final result = <Map<String, dynamic>>[];
  for (final item in selected) {
    final type = linkProperty(item, 'type');
    final size = linkProperty(item, 'size');
    final hash = linkProperty(item, 'hash');
    if (!legacyNullish(size) && size is! String) throw Exception('$type size type no match');
    if (source == 'kg' && hash is! String) throw Exception('$type hash type no match');
    result.add(legacyNullish(hash) ? {'type': type, 'size': size} : {'type': type, 'size': size, 'hash': hash});
  }
  if (result.isEmpty) throw Exception('quality no match');
  return result;
}

class VerifyRule {
  final String key;
  /// 'string' | 'number' | 'object' | 'boolean'
  final List<String>? types;
  final int? max;
  final int? min;
  final bool required;
  const VerifyRule(this.key, {this.types, this.max, this.min, this.required = false});
}

String _typeOf(dynamic v) {
  if (v is String) return 'string';
  if (v is num) return 'number';
  if (v is bool) return 'boolean';
  return 'object';
}

Map<String, dynamic> dataVerify(List<VerifyRule> rules, dynamic data) {
  final newData = <String, dynamic>{};
  for (final rule in rules) {
    if (legacyNullish(data)) throw LegacyTypeError('Cannot convert ${legacyString(data)} value to object');
    final val = legacyProperty(data, rule.key);
    if (rule.required && legacyNullish(val)) throw Exception('${rule.key} missing');
    if (!legacyNullish(val)) {
      if (rule.types != null && !rule.types!.contains(_typeOf(val))) throw Exception('${rule.key} type no match');
      if (legacyTruthy(rule.max) && legacyString(val).length > rule.max!) throw Exception('${rule.key} max length no match');
      if (legacyTruthy(rule.min) && legacyString(val).length > rule.min!) throw Exception('${rule.key} min length no match');
    }
    newData[rule.key] = val;
  }
  return newData;
}
