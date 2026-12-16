String nativeText(String value) => String.fromCharCodes(
  value.runes.map((rune) => rune >= 0xd800 && rune <= 0xdfff ? 0xfffd : rune),
);
