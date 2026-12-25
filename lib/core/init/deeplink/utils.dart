import 'package:flutter/services.dart' show PlatformException;
import '../../../lang/i18n.dart';
import '../../../utils/tools.dart';
import '../../../utils/legacy_string.dart';
import '../../../config/legacy_values.dart';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/legacy_type_error.dart';
import '../../../utils/legacy_error.dart';
import '../../../utils/legacy_json.dart';

/// 按 JavaScript decodeURIComponent 的语义解码链接片段。
///
/// JS 版允许字面 Unicode 与转义混用，而 Dart 的 URI 解码只接受 ASCII 且会去掉开头的 UTF-8 BOM，所以走
/// legacy 实现。任何非法转义或 UTF-8 序列都抛 URIError「Malformed decodeURI input」，与 Hermes
/// （lib/VM/JSLib/escape.cpp）的报错一致。
String decodeLinkComponent(String value) {
  try {
    return legacyDecodeURIComponent(value);
  } on FormatException {
    throw const LegacyError('Malformed decodeURI input', name: 'URIError');
  } on ArgumentError {
    throw const LegacyError('Malformed decodeURI input', name: 'URIError');
  }
}

/// 按 JS 语义解析链接里的 JSON；无效时抛 SyntaxError，错误信息格式与原版一致。
dynamic parseLinkJson(String source) {
  try {
    return legacyJsonDecode(source);
  } on FormatException catch (e) {
    throw LegacyError('JSON Parse error: ${e.message}', name: 'SyntaxError');
  }
}

/// 弹出链接处理失败的提示框。
void errorDialog(String message) {
  tipDialog(message: i18n.t('deep_link__handle_error_tip', {'message': message}), btnText: i18n.t('ok'));
}

/// 生成错误提示文本。原版应用显示的是 JS 的 err.message，所以这里去掉 Dart 的 `Exception: ` 前缀。
String linkErrorMessage(Object error) {
  if (error is PlatformException) return error.message ?? 'Error not specified.';
  final text = error.toString();
  return error is Exception && text.startsWith('Exception: ')
      ? text.substring('Exception: '.length)
      : text;
}

/// 链接允许的平台来源。
const sources = ['kw', 'kg', 'tx', 'wy', 'mg'];

/// 来源不在 [sources] 中时抛异常。
void sourceVerify(dynamic source) {
  if (!sources.contains(source)) throw Exception('Source no match');
}

/// 链接允许的音质类型。
const qualitys = ['128k', '320k', 'flac', 'flac24bit'];

/// 按 JS 语义读属性：[value] 为 null/undefined 时抛与 JS 相同文案的 TypeError。
dynamic linkProperty(dynamic value, String key) {
  if (legacyNullish(value)) {
    throw LegacyTypeError("Cannot read property '$key' of ${legacyString(value)}");
  }
  return legacyProperty(value, key);
}

/// 校验并筛选链接里的音质列表，只保留 [qualitys] 中的类型。
///
/// size 必须是字符串（可缺省）；kg 来源还要求 hash 为字符串。筛选后为空时抛异常。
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

/// [dataVerify] 的单个字段规则。
class VerifyRule {
  final String key;

  /// 允许的 JS 类型：'string'、'number'、'object'、'boolean'。
  final List<String>? types;
  final int? max;
  final int? min;
  final bool required;
  const VerifyRule(this.key, {this.types, this.max, this.min, this.required = false});
}

/// 近似 JS 的 typeof。
String _typeOf(dynamic v) {
  if (v is String) return 'string';
  if (v is num) return 'number';
  if (v is bool) return 'boolean';
  return 'object';
}

/// 按 [rules] 校验链接数据并只保留规则中列出的字段；缺必填字段、类型或长度不符时抛异常。
///
/// 注意：min 的判断与 max 一样写作「长度 >」，实际并不检查最小长度。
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
