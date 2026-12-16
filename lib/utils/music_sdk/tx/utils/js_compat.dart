import '../../../legacy_string.dart' show legacyString;

/// 安全地按路径读取 JSON 数据（相当于 JS 的可选链 `a?.b?.[0]`），类型不符时返回 null
dynamic pick(dynamic obj, List<Object> path) {
  dynamic cur = obj;
  for (final key in path) {
    if (key is String) {
      if (cur is! Map) return null;
      cur = cur[key];
    } else if (key is int) {
      if (cur is! List || key < 0 || key >= cur.length) return null;
      cur = cur[key];
    } else {
      return null;
    }
  }
  return cur;
}

/// JS `Number(v)`（无法转换返回 null）
num? toNum(dynamic v) {
  if (v == null) return null;
  if (v is num) return v;
  if (v is bool) return v ? 1 : 0;
  final s = v.toString().trim();
  if (s.isEmpty) return 0;
  return num.tryParse(s);
}

/// JS 宽松相等 `a == b`（只处理数字/字符串/null）
bool looseEq(dynamic a, dynamic b) {
  if (a == null || b == null) return a == null && b == null;
  if (a is num && b is num) return a == b;
  if (a is num || b is num) {
    final na = toNum(a), nb = toNum(b);
    return na != null && nb != null && na == nb;
  }
  return a.toString() == b.toString();
}

/// JS 真值判断
bool truthy(dynamic v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// JS `String(v)`
String jsStr(dynamic v) => legacyString(v);
