import 'dart:convert';
import 'dart:typed_data';

/// 按 Java `new String(bytes, UTF_8)` 的规则解码（原生 FileSystem.readFile 的行为）：保留 BOM，非法输入替换为 U+FFFD。
/// 差异点：Java 把一个编码后的代理码位（ED A0–BF xx，或其合法的截断前缀）整体当作一个非法序列，
/// 只产生一个替换字符；Dart 会对其中每个字节各替换一次，所以先手动替换成一个 U+FFFD。
String decodeJavaUtf8(Uint8List bytes) {
  // 前面垫一个 'x' 再在结果里去掉，防止开头的 BOM 被 Dart 解码器吞掉。
  final normalized = BytesBuilder(copy: false)..addByte(0x78);
  var start = 0;
  var index = 0;
  while (index + 1 < bytes.length) {
    if (bytes[index] != 0xed ||
        bytes[index + 1] < 0xa0 ||
        bytes[index + 1] > 0xbf) {
      index++;
      continue;
    }
    normalized.add(Uint8List.sublistView(bytes, start, index));
    normalized.add(const [0xef, 0xbf, 0xbd]);
    index += 2;
    if (index < bytes.length && (bytes[index] & 0xc0) == 0x80) index++;
    start = index;
  }
  normalized.add(Uint8List.sublistView(bytes, start));
  return utf8.decode(normalized.takeBytes(), allowMalformed: true).substring(1);
}
