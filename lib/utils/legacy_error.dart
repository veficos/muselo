import 'legacy_undefined.dart';

/// 对应原版 JS 模块抛出的 Error，可读取 message / name 属性。
/// toString 保持 Dart Exception 的显示格式，供现有的错误展示使用；通信协议应读取字段，不要从显示文本里解析 message。
class LegacyError implements Exception, LegacyPropertyObject {
  const LegacyError(this.message, {this.name = 'Error'});
  final String message;
  final String name;

  @override
  dynamic readProperty(String key) => switch (key) {
    'message' => message,
    'name' => name,
    _ => legacyUndefined,
  };

  @override
  String toString() => 'Exception: $message';
}
