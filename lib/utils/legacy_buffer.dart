// Buffer decoding follows the default Metro-resolved buffer 5.7.1.
// Copyright (c) Feross Aboukhadijeh and contributors. MIT licensed.
// License: android/app/src/main/assets/react-native-buffer-LICENSE.txt (shipped).
import 'dart:convert';
import 'dart:typed_data';

/// Buffer.from(text, 'base64') cleanup and base64-js trailing-character rules.
Uint8List legacyBufferBase64(String text) {
  var clean = text.split('=').first.replaceAll(RegExp(r'[^+/0-9A-Za-z_-]'), '');
  if (clean.length < 2) return Uint8List(0);
  if (clean.length % 4 == 1) {
    clean = clean.substring(0, clean.length - 1);
  }
  clean = clean.replaceAll('-', '+').replaceAll('_', '/');
  clean = clean.padRight((clean.length + 3) ~/ 4 * 4, '=');
  return base64.decode(clean);
}

/// Buffer emits one replacement character per invalid byte, preserving BOM.
/// Dart's forgiving UTF-8 codec instead groups some malformed byte sequences.
String legacyBufferUtf8(List<int> bytes) {
  final result = StringBuffer();
  for (var i = 0; i < bytes.length;) {
    final first = bytes[i];
    final width = first > 0xef
        ? 4
        : first > 0xdf
        ? 3
        : first > 0xbf
        ? 2
        : 1;
    int? point;
    if (width == 1 && first < 0x80) {
      point = first;
    } else if (width > 1 && i + width <= bytes.length) {
      var value = first & (width == 2 ? 0x1f : 0x0f);
      var continuation = true;
      for (var j = 1; j < width; j++) {
        final byte = bytes[i + j];
        if (byte & 0xc0 != 0x80) continuation = false;
        value = (value << 6) | (byte & 0x3f);
      }
      final minimum = width == 2
          ? 0x80
          : width == 3
          ? 0x800
          : 0x10000;
      if (continuation &&
          value >= minimum &&
          value < 0x110000 &&
          (value < 0xd800 || value > 0xdfff)) {
        point = value;
      }
    }
    if (point == null) {
      result.writeCharCode(0xfffd);
      i++;
    } else {
      result.writeCharCode(point);
      i += width;
    }
  }
  return result.toString();
}
