import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../../../crypto_utils.dart' as c;
import '../../../legacy_json.dart';
import '../../../legacy_string.dart' show legacyString;
import '../../../legacy_type_error.dart';
import '../../../legacy_undefined.dart';
import '../../../../config/legacy_values.dart' show legacyNumberString;
import '../../utils.dart' show toMD5;

final _iv = Uint8List.fromList(utf8.encode('0102030405060708'));
final _presetKey = Uint8List.fromList(utf8.encode('0CoJUm6Qyw8W8jud'));
const _publicKey =
    '-----BEGIN PUBLIC KEY-----\nMIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDgtQn2JZ34ZC28NWYpAUd98iZ37BUrX/aKzmFbt7clFSs6sXqHauqKWqdtLkF2KexO40H1YTX8z2lSgBBOAxLsvaklV8k4cBFK9snQXE9/DDaFt6Rr7iVZMldczhC0JNgTz+SHXT6CBHuX3e9SdB1Ua44oncaTWz7OBGLbCiK45wIDAQAB\n-----END PUBLIC KEY-----';
final _eapiKey = Uint8List.fromList(utf8.encode('e82ckenh8dichen8'));

final _random = Random();

/// AES 加密，返回原始密文字节
Uint8List _aesEncrypt(
  List<int> data,
  String mode,
  Uint8List key,
  Uint8List? iv,
) {
  return base64.decode(
    c.aesEncryptSync(
      base64.encode(data),
      base64.encode(key),
      iv == null ? '' : base64.encode(iv),
      mode,
    ),
  );
}

Uint8List _rsaEncrypt(List<int> buffer, String key) {
  final padded = Uint8List(128)..setAll(128 - buffer.length, buffer);
  return base64.decode(
    c.rsaEncryptSync(base64.encode(padded), key, c.RsaPadding.noPadding),
  );
}

/// Keep the original single random draw and decimal substring, including short
/// keys that the native AES implementation rejects.
String _randomSecretKey() {
  final text = legacyNumberString(_random.nextDouble());
  return text.substring(min(2, text.length), min(18, text.length));
}

String? _jsonText(Object? object) {
  if (object is LegacyUndefined || object is Function) return null;
  try {
    return legacyJsonEncode(object);
  } on JsonCyclicError {
    throw LegacyTypeError('TypeError: cyclical structure in JSON object');
  } on JsonUnsupportedObjectError catch (error) {
    if (error.unsupportedObject is BigInt) {
      throw LegacyTypeError('TypeError: Do not know how to serialize a BigInt');
    }
    rethrow;
  }
}

List<int> _jsonBytes(String? text) {
  if (text == null) {
    throw LegacyTypeError(
      'TypeError: The first argument must be one of type string, Buffer, '
      'ArrayBuffer, Array, or Array-like Object. Received type undefined',
    );
  }
  return utf8.encode(text);
}

String _text(Object? value) {
  try {
    return legacyString(value);
  } on ArgumentError {
    throw LegacyTypeError(
      'TypeError: Cannot determine default value of object',
    );
  }
}

Map<String, String> weapi(Object? object, [String? secretKeyOverride]) {
  final text = _jsonText(object);
  final secretKey = secretKeyOverride ?? _randomSecretKey();
  final first = base64.encode(
    _aesEncrypt(
      _jsonBytes(text),
      c.AesMode.cbc128Pkcs7Padding,
      _presetKey,
      _iv,
    ),
  );
  return {
    'params': base64.encode(
      _aesEncrypt(
        utf8.encode(first),
        c.AesMode.cbc128Pkcs7Padding,
        Uint8List.fromList(utf8.encode(secretKey)),
        _iv,
      ),
    ),
    'encSecKey': c.hexEncode(
      _rsaEncrypt(utf8.encode(secretKey).reversed.toList(), _publicKey),
    ),
  };
}

Map<String, String> eapi(Object? url, Object? object) {
  final text = object == null || object is Map || object is List
      ? _jsonText(object)
      : object;
  final message = 'nobody${_text(url)}use${_text(text)}md5forencrypt';
  final digest = toMD5(message);
  final data = '${_text(url)}-36cd479b6b5-${_text(text)}-36cd479b6b5-$digest';
  return {
    'params': c
        .hexEncode(
          _aesEncrypt(
            utf8.encode(data),
            c.AesMode.ecb128NoPadding,
            _eapiKey,
            null,
          ),
        )
        .toUpperCase(),
  };
}
