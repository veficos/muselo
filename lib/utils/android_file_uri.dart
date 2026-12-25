/// 按 Android `Uri.parse(url).getPath()` 的规则（原版图片加载器的行为）取 `file://` 字符串的路径：
/// 路径在第一个 '?' 或 '#' 处截止，并解码百分号转义；解码失败返回未解码的路径。
/// 与 Uri.toFilePath 不同，带 fragment 也不会抛异常——例如为 "a&#b.mp3" 提取的封面会解析成不存在的 "a&"，
/// 这是刻意保持的原版行为。
String androidFileUriPath(String url) {
  var path = url.substring('file://'.length);
  final end = path.indexOf(RegExp(r'[?#]'));
  if (end >= 0) path = path.substring(0, end);
  try {
    return Uri.decodeFull(path);
  } catch (_) {
    return path;
  }
}
