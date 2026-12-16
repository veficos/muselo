import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import '../../legacy_buffer.dart';
import 'js_compat.dart';

final _bufKey = utf8.encode('yeelion');
final _bufKeyLen = _bufKey.length;

/// Original Buffer UTF-8 preserves BOM and replaces each invalid byte.
String _bufToString(List<int> bytes) => legacyBufferUtf8(bytes);

int _indexOf(Uint8List buf, List<int> sub) {
  outer:
  for (var i = 0; i <= buf.length - sub.length; i++) {
    for (var j = 0; j < sub.length; j++) {
      if (buf[i + j] != sub[j]) continue outer;
    }
    return i;
  }
  return -1;
}

Future<String> _decodeLyric(List<int> rawData, bool isGetLyricx) async {
  final buf = rawData is Uint8List ? rawData : Uint8List.fromList(rawData);
  final head = _bufToString(buf.sublist(0, buf.length < 10 ? buf.length : 10));
  if (head.toLowerCase() != 'tp=content') return '';
  final index = _indexOf(buf, const [13, 10, 13, 10]);
  final lrcData = ZLibCodec().decode(buf.sublist(index + 4));
  if (!isGetLyricx) return _bufToString(lrcData);
  final bufStr = nodeBase64Decode(_bufToString(lrcData));
  final bufStrLen = bufStr.length;
  final output = Uint8List(bufStrLen);
  var i = 0;
  while (i < bufStrLen) {
    var j = 0;
    while (j < _bufKeyLen && i < bufStrLen) {
      output[i] = bufStr[i] ^ _bufKey[j];
      i++;
      j++;
    }
  }
  return _bufToString(output);
}

Future<String> decodeLyric({
  required List<int> lrcBuffer,
  required bool isGetLyricx,
}) async {
  final lrc = await _decodeLyric(lrcBuffer, isGetLyricx);
  return lrc;
}
