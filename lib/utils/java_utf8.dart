import 'dart:convert';
import 'dart:typed_data';

/// FileSystem.readFile uses Java's String(bytes, UTF_8): retain the BOM and
/// replace malformed input. Java consumes an encoded surrogate (or its valid
/// truncated prefix) as one malformed sequence; Dart rejects each of its bytes.
String decodeJavaUtf8(Uint8List bytes) {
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
