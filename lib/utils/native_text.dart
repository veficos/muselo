/// 把孤立的 UTF-16 代理项（截断的 emoji 等）替换为 U+FFFD。
/// Flutter 的文字排版与语义树遇到非良构 UTF-16 会抛异常，所以显示外部来源的文字（歌词、评论、标签、菜单）前都要先过一遍。
String nativeText(String value) => String.fromCharCodes(
  value.runes.map((rune) => rune >= 0xd800 && rune <= 0xdfff ? 0xfffd : rune),
);
