import 'dart:collection';

// 移植原版 JS 逻辑所需的 undefined / 属性读取语义。

/// JS 中缺失的属性（undefined），与显式的 JSON null 区分开。
/// 平台 SDK 的响应读取和依赖它的搜索状态共用。
abstract class LegacyUndefined {
  const LegacyUndefined();

  @override
  String toString() => 'undefined';
}

/// 普通的 undefined 值。
class LegacyMissing extends LegacyUndefined {
  const LegacyMissing();
}

/// undefined 的共享实例。
const legacyUndefined = LegacyMissing();

/// 是否为 null 或 undefined（JS 的 nullish）。
bool legacyNullish(dynamic value) => value == null || value is LegacyUndefined;

/// 可按 JS 方式读取属性的对象。
abstract interface class LegacyPropertyObject {
  dynamic readProperty(String key);
}

/// JS 数组上的命名属性（非下标）；它们不参与数组的 JSON 序列化，所以单独存放。
final legacyArrayNamedProperties = Expando<Map<String, dynamic>>();

/// 模拟 JS 的普通属性读取 `value[key]`，包括字符串等基本类型的装箱读取（length、下标）。
/// 不存在时返回 [legacyUndefined]；对 null / undefined 读属性抛 [ArgumentError]。
dynamic legacyProperty(dynamic value, String key) {
  if (legacyNullish(value)) throw ArgumentError('Cannot read property $key');
  if (value is LegacyPropertyObject) return value.readProperty(key);
  if (value is LegacySongMap) return value.readProperty(key);
  if (value is Map) {
    return value.containsKey(key) ? value[key] : legacyUndefined;
  }
  if (value is List || value is String) {
    if (value is List && legacyArrayNamedProperties[value]?.containsKey(key) == true) {
      return legacyArrayNamedProperties[value]![key];
    }
    if (key == 'length') return value.length;
    final index = int.tryParse(key);
    if (index != null &&
        index >= 0 &&
        '$index' == key &&
        index < value.length) {
      return value[index];
    }
  }
  return legacyUndefined;
}

/// 歌曲对象的 Map 包装：对 Dart 界面和编解码器而言，值为 undefined 的字段等同不存在（读出 null、不出现在 keys 中）。
/// 底层仍保留这些字段的位置，之后给它赋值时保持 JS 的插入顺序（例如 filterMusicList 补上 singer）。
/// 嵌套的音质 Map / 条目保持原引用，不做复制。
class LegacySongMap extends MapBase<String, dynamic> {
  LegacySongMap(this._properties);
  final Map<String, dynamic> _properties;

  /// 按 JS 语义读取，能读到 undefined。
  dynamic readProperty(String key) =>
      _properties.containsKey(key) ? _properties[key] : legacyUndefined;

  @override
  dynamic operator [](Object? key) {
    final value = _properties[key];
    return value is LegacyUndefined ? null : value;
  }

  @override
  void operator []=(String key, dynamic value) => _properties[key] = value;

  @override
  Iterable<String> get keys =>
      _properties.keys.where((key) => _properties[key] is! LegacyUndefined);

  @override
  bool containsKey(Object? key) =>
      _properties.containsKey(key) && _properties[key] is! LegacyUndefined;

  @override
  void clear() => _properties.clear();

  @override
  dynamic remove(Object? key) {
    final value = _properties.remove(key);
    return value is LegacyUndefined ? null : value;
  }
}

/// 把 [value] 包装为 [LegacySongMap]（不复制）。
Map<String, dynamic> legacySongObject(Map<String, dynamic> value) =>
    LegacySongMap(value);

/// 歌曲对象的浅拷贝，等价于 JS `{...value, ...overrides}`，保留隐藏的 undefined 字段。
/// null / 基本类型按 JS 对象展开语义处理（列表与字符串按下标展开，其他得到空对象）。
Map<String, dynamic> legacySongCopy(
  dynamic value, [
  Map<String, dynamic> overrides = const {},
]) {
  final Map<String, dynamic> properties;
  if (value is LegacySongMap) {
    properties = Map<String, dynamic>.from(value._properties);
  } else if (value is Map) {
    properties = Map<String, dynamic>.from(value);
  } else if (value is List || value is String) {
    properties = {for (var i = 0; i < value.length; i++) '$i': value[i]};
  } else {
    properties = {};
  }
  properties.addAll(overrides);
  return legacySongObject(properties);
}
