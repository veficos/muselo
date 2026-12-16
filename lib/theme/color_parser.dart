import 'dart:ui';

final _rgbRxp = RegExp(r'rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+)\s*)?\)');
final Map<String, Color> _cache = {};

/// 解析 CSS 颜色字符串：rgb()/rgba()/#rgb/#rrggbb/#rrggbbaa/transparent
Color parseColor(String? str, [Color fallback = const Color(0x00000000)]) {
  if (str == null || str.isEmpty) return fallback;
  final cached = _cache[str];
  if (cached != null) return cached;
  Color? c;
  final s = str.trim();
  if (s == 'transparent') {
    c = const Color(0x00000000);
  } else if (s.startsWith('#')) {
    var hex = s.substring(1);
    if (hex.length == 3 || hex.length == 4) hex = hex.split('').map((e) => '$e$e').join();
    if (hex.length == 6) {
      c = Color(int.parse('FF$hex', radix: 16));
    } else if (hex.length == 8) {
      c = Color(int.parse(hex.substring(6) + hex.substring(0, 6), radix: 16));
    }
  } else {
    final m = _rgbRxp.firstMatch(s);
    if (m != null) {
      final r = double.parse(m.group(1)!).round();
      final g = double.parse(m.group(2)!).round();
      final b = double.parse(m.group(3)!).round();
      final a = m.group(4) == null ? 1.0 : double.parse(m.group(4)!);
      c = Color.fromARGB((a * 255).round(), r, g, b);
    }
  }
  c ??= fallback;
  _cache[str] = c;
  return c;
}
