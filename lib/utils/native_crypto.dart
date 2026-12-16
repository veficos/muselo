import 'dart:io';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:jni/jni.dart';
import 'native_bridge_text.dart';

@visibleForTesting
bool nativeCryptoEnabled = Platform.isAndroid;
bool get usesNativeCrypto => nativeCryptoEnabled;

/// Background isolates (user API script thread) have no JNI-bound Java
/// cipher; they use the Dart implementation of the same Java semantics.
void useDartCryptoInThisIsolate() => nativeCryptoEnabled = false;

const _channel = MethodChannel('com.muselo.app/crypto');
final _classes = <String, JClass>{};
final _methods = <String, JStaticMethodId>{};

/// Keeps the native exception distinct from the empty string returned by the
/// original Java cipher methods when they catch a cryptographic failure.
class NativeCryptoException implements Exception {
  final String message;
  NativeCryptoException(this.message);
  @override
  String toString() => message;
}

String nativeRsaKey(String key, bool decrypt) {
  final kind = decrypt ? 'PRIVATE' : 'PUBLIC';
  return key
      .replaceFirst('-----BEGIN $kind KEY-----', '')
      .replaceFirst('-----END $kind KEY-----', '');
}

String nativeCipher(bool aes, bool decrypt, List<String> arguments) {
  final name = aes ? 'AES' : 'RSA';
  final method = aes
      ? (decrypt ? 'decrypt' : 'encrypt')
      : (decrypt ? 'decryptRSAToString' : 'encryptRSAToString');
  try {
    return using((arena) {
      final cls = _classes.putIfAbsent(
        name,
        () => JClass.forName('com/muselo/app/crypto/$name'),
      );
      final signature =
          '(${'Ljava/lang/String;' * arguments.length})Ljava/lang/String;';
      final id = _methods.putIfAbsent(
        '$name.$method',
        () => cls.staticMethodId(method, signature),
      );
      final values = [
        for (final argument in arguments)
          nativeBridgeText(argument).toJString()..releasedBy(arena),
      ];
      final result = id.call(cls, JString.type, values);
      return result.toDartString(releaseOriginal: true);
    });
  } on JniException catch (error) {
    throw NativeCryptoException(error.message);
  }
}

Future<String> nativeCryptoCall(String method, List<dynamic> arguments) async {
  return (await _channel.invokeMethod<String>(method, arguments))!;
}

Future<({String publicKey, String privateKey})> nativeGenerateRsaKey() async {
  final keys = (await _channel.invokeMapMethod<String, dynamic>(
    'generateRsaKey',
    const [],
  ))!;
  return (
    publicKey:
        '-----BEGIN PUBLIC KEY-----\n${keys['publicKey']}-----END PUBLIC KEY-----',
    privateKey:
        '-----BEGIN PRIVATE KEY-----\n${keys['privateKey']}-----END PRIVATE KEY-----',
  );
}
