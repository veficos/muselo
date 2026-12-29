import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/crypto_utils.dart';

void main() {
  final key = base64.encode(utf8.encode('0123456789abcdef'));
  final iv = base64.encode(utf8.encode('fedcba9876543210'));
  final text = base64.encode(utf8.encode('歌词 lyric'));

  test('AES CBC and ECB round trip', () {
    for (final (mode, ivArg) in [(AesMode.cbc128Pkcs7Padding, iv), (AesMode.ecb128NoPadding, '')]) {
      final enc = aesEncryptSync(text, key, ivArg, mode);
      expect(enc, isNotEmpty);
      expect(aesDecryptSync(enc, key, ivArg, mode), '歌词 lyric');
    }
  });

  test('RSA OAEP round trip with a generated key', () async {
    final pair = await generateRsaKey();
    final enc = rsaEncryptSync(text, pair.publicKey, RsaPadding.oaepWithSHA1AndMGF1Padding);
    expect(enc, isNotEmpty);
    expect(rsaDecryptSync(enc, pair.privateKey, RsaPadding.oaepWithSHA1AndMGF1Padding), isNotEmpty);
  });
}
