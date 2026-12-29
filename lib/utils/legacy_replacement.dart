/// 按 JS `String.prototype.replace` 的替换串规则替换，支持 `$$`、`$&`、`` $` `` 与 `$'`（本应用的占位符不含捕获组）。
///
/// 每次匹配的前缀 / 后缀都取自替换前的原始 [input]。未知记号（包括没有捕获组时的 `$1`）按字面保留。
String replaceWithJsTokens(
  String input,
  Pattern search,
  String replacement, {
  bool replaceAll = false,
}) {
  String expand(Match match) {
    final out = StringBuffer();
    for (var i = 0; i < replacement.length; i++) {
      if (replacement[i] == r'$' && i + 1 < replacement.length) {
        final value = switch (replacement[i + 1]) {
          r'$' => r'$',
          '&' => match[0]!,
          '`' => input.substring(0, match.start),
          "'" => input.substring(match.end),
          _ => null,
        };
        if (value != null) {
          out.write(value);
          i++;
          continue;
        }
      }
      out.write(replacement[i]);
    }
    return out.toString();
  }

  return replaceAll
      ? input.replaceAllMapped(search, expand)
      : input.replaceFirstMapped(search, expand);
}
