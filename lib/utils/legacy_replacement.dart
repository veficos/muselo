/// JS replacement-string tokens for the app's non-capturing placeholders.
///
/// Each match reads its prefix/suffix from [input], before this replacement.
/// Unknown tokens (including $1 without capture groups) remain literal.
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
