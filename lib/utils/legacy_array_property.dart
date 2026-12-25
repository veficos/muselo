import 'legacy_string.dart';
import 'legacy_undefined.dart';

/// 以值的形式读到的 JS 数组原型方法（只读 name / length，从不调用）。
/// 保存选中项的路径会读到它：必须保留这个对象及其类型，直到后续读取元数据时像原版一样失败；
/// 若直接丢弃，会错误地跳过原版在失败前已经做出的部分状态变更。
class LegacyArrayBuiltin implements LegacyPropertyObject {
  const LegacyArrayBuiltin(this.name, this.length);
  final String name;
  final int length;

  @override
  dynamic readProperty(String key) => switch (key) {
    'name' => name,
    'length' => length,
    _ => legacyUndefined,
  };
}

// Array.prototype 上的方法及其 length（形参个数），与 JS 引擎一致。
const _builtins = <String, LegacyArrayBuiltin>{
  'toString': LegacyArrayBuiltin('toString', 0),
  'toLocaleString': LegacyArrayBuiltin('toLocaleString', 0),
  'at': LegacyArrayBuiltin('at', 1),
  'concat': LegacyArrayBuiltin('concat', 1),
  'join': LegacyArrayBuiltin('join', 1),
  'push': LegacyArrayBuiltin('push', 1),
  'sort': LegacyArrayBuiltin('sort', 1),
  'forEach': LegacyArrayBuiltin('forEach', 1),
  'flat': LegacyArrayBuiltin('flat', 0),
  'flatMap': LegacyArrayBuiltin('flatMap', 1),
  'keys': LegacyArrayBuiltin('keys', 0),
  'values': LegacyArrayBuiltin('values', 0),
  'entries': LegacyArrayBuiltin('entries', 0),
  'constructor': LegacyArrayBuiltin('Array', 1),
  'slice': LegacyArrayBuiltin('slice', 2),
  'splice': LegacyArrayBuiltin('splice', 2),
  'copyWithin': LegacyArrayBuiltin('copyWithin', 2),
  'pop': LegacyArrayBuiltin('pop', 0),
  'shift': LegacyArrayBuiltin('shift', 0),
  'unshift': LegacyArrayBuiltin('unshift', 1),
  'indexOf': LegacyArrayBuiltin('indexOf', 1),
  'lastIndexOf': LegacyArrayBuiltin('lastIndexOf', 1),
  'every': LegacyArrayBuiltin('every', 1),
  'some': LegacyArrayBuiltin('some', 1),
  'map': LegacyArrayBuiltin('map', 1),
  'filter': LegacyArrayBuiltin('filter', 1),
  'fill': LegacyArrayBuiltin('fill', 1),
  'find': LegacyArrayBuiltin('find', 1),
  'findIndex': LegacyArrayBuiltin('findIndex', 1),
  'findLast': LegacyArrayBuiltin('findLast', 1),
  'findLastIndex': LegacyArrayBuiltin('findLastIndex', 1),
  'reduce': LegacyArrayBuiltin('reduce', 1),
  'reduceRight': LegacyArrayBuiltin('reduceRight', 1),
  'reverse': LegacyArrayBuiltin('reverse', 0),
  'includes': LegacyArrayBuiltin('includes', 1),
  'valueOf': LegacyArrayBuiltin('valueOf', 0),
  'hasOwnProperty': LegacyArrayBuiltin('hasOwnProperty', 1),
  'isPrototypeOf': LegacyArrayBuiltin('isPrototypeOf', 1),
  'propertyIsEnumerable': LegacyArrayBuiltin('propertyIsEnumerable', 1),
  '__defineGetter__': LegacyArrayBuiltin('__defineGetter__', 2),
  '__defineSetter__': LegacyArrayBuiltin('__defineSetter__', 2),
  '__lookupGetter__': LegacyArrayBuiltin('__lookupGetter__', 1),
  '__lookupSetter__': LegacyArrayBuiltin('__lookupSetter__', 1),
};
final List<dynamic> _arrayPrototype = <dynamic>[];

/// 模拟 JS 的 `list[key]`：key 先转字符串，只有规范的十进制下标才按元素读取，其他 key 查 length、__proto__ 与原型方法，
/// 都不命中时返回 undefined。
dynamic legacyArrayProperty(List<dynamic> list, dynamic rawKey) {
  final key = legacyString(rawKey);
  if (key == 'length') return list.length;
  final index = int.tryParse(key);
  if (index != null && index >= 0 && '$index' == key && index < list.length) {
    return list[index];
  }
  if (key == '__proto__') return _arrayPrototype;
  return _builtins[key] ?? legacyUndefined;
}
