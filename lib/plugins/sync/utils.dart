import 'dart:convert';
import 'dart:typed_data';

import '../../utils/crypto_utils.dart';
import '../../utils/legacy_undefined.dart';
import '../../config/legacy_values.dart';

/// AES-128-ECB（PKCS7 填充），text 为明文，b64Key 为 base64 密钥，返回 base64 密文
/// quick-base64's btoa stores each UTF-16 code unit in a Uint8Array.
/// Preserve those low bytes, including non-Latin1 device names and surrogates.
String aesEncrypt(String text, String b64Key) {
  return aesEncryptSync(base64.encode(Uint8List.fromList(text.codeUnits)), b64Key, '', AesMode.ecb128NoPadding);
}

String aesDecrypt(String text, String b64Key) {
  return aesDecryptSync(text, b64Key, '', AesMode.ecb128NoPadding);
}

String rsaDecrypt(Uint8List buffer, String key) {
  return rsaDecryptSync(base64.encode(buffer), key, RsaPadding.oaepWithSHA1AndMGF1Padding);
}

/// 与 JS `JSON.stringify` 输出一致的序列化（整数值的 double 输出为整数，NaN/Infinity 输出 null）
String jsonStringify(dynamic value) {
  final sb = StringBuffer();
  void write(dynamic v) {
    if (v == null) {
      sb.write('null');
    } else if (v is bool) {
      sb.write(v ? 'true' : 'false');
    } else if (v is int) {
      sb.write(v);
    } else if (v is double) {
      if (v.isNaN || v.isInfinite) {
        sb.write('null');
      } else {
        sb.write(legacyNumberString(v));
      }
    } else if (v is String) {
      sb.write(jsonEncode(v));
    } else if (v is Map) {
      sb.write('{');
      var first = true;
      v.forEach((k, val) {
        if (val is Function || val is LegacyUndefined) return;
        if (!first) sb.write(',');
        first = false;
        sb.write(jsonEncode(k.toString()));
        sb.write(':');
        write(val);
      });
      sb.write('}');
    } else if (v is Iterable) {
      sb.write('[');
      var first = true;
      for (final item in v) {
        if (!first) sb.write(',');
        first = false;
        write(item is Function || item is LegacyUndefined ? null : item);
      }
      sb.write(']');
    } else {
      sb.write(jsonEncode(v));
    }
  }

  write(value);
  return sb.toString();
}
