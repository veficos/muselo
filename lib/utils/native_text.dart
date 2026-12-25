/// 把孤立的 UTF-16 代理项（截断的 emoji 等）换成 U+FFFD：Flutter 的文字排版与语义在遇到
/// 非良构 UTF-16 时会抛异常，显示外部来源的文字（歌词、评论、标签、菜单）前先过一遍。
String nativeText(String value) => String.fromCharCodes(
  value.runes.map((rune) => rune >= 0xd800 && rune <= 0xdfff ? 0xfffd : rune),
);
