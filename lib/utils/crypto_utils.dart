import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as c;
// 只逐个引入用到的算法：引入 export.dart 会经算法注册表把全部摘要 / 加密算法编进二进制（约 900 KB）。
import 'package:pointycastle/api.dart';
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/asymmetric/api.dart';
import 'package:pointycastle/asymmetric/oaep.dart';
import 'package:pointycastle/asymmetric/rsa.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:pointycastle/block/modes/ecb.dart';
import 'package:pointycastle/key_generators/api.dart';
import 'package:pointycastle/key_generators/rsa_key_generator.dart';
import 'package:pointycastle/random/fortuna_random.dart';

// 给自定义源脚本使用的 AES / RSA / MD5 工具，模式名沿用原生端 Java Cipher 的写法；
// 字符串接口（*Sync）出错时返回空字符串而不抛异常。

const _publicKeyStart = '-----BEGIN PUBLIC KEY-----';
const _publicKeyEnd = '-----END PUBLIC KEY-----';
const _privateKeyStart = '-----BEGIN PRIVATE KEY-----';
const _privateKeyEnd = '-----END PRIVATE KEY-----';

/// 支持的 RSA 填充模式名。
class RsaPadding {
  static const oaepWithSHA1AndMGF1Padding =
      'RSA/ECB/OAEPWithSHA1AndMGF1Padding';
  static const noPadding = 'RSA/ECB/NoPadding';
}

/// 支持的 AES 模式名。
class AesMode {
  static const cbc128Pkcs7Padding = 'AES/CBC/PKCS7Padding';

  /// 名字虽叫 NoPadding，但原生端 Cipher.getInstance("AES") 实际是 AES/ECB/PKCS5Padding，这里同样做 PKCS 填充。
  static const ecb128NoPadding = 'AES';
}

String toMD5(String str) => c.md5.convert(utf8.encode(str)).toString();

Uint8List b64Decode(String s) =>
    base64.decode(base64.normalize(s.replaceAll(RegExp(r'\s'), '')));

/// AES 加密并做 PKCS7 填充；CBC 模式下 [iv] 截断或补零到 16 字节，其他模式按 ECB 处理。
Uint8List aesEncryptBytes(
  Uint8List data,
  Uint8List key,
  Uint8List? iv,
  String mode,
) {
  final BlockCipher cipher;
  if (mode == AesMode.cbc128Pkcs7Padding) {
    final finalIv = Uint8List(16)
      ..setRange(0, min(16, iv?.length ?? 0), iv ?? Uint8List(0));
    cipher = CBCBlockCipher(AESEngine())
      ..init(true, ParametersWithIV(KeyParameter(key), finalIv));
  } else {
    cipher = ECBBlockCipher(AESEngine())..init(true, KeyParameter(key));
  }
  final padded = _pkcs7Pad(data, 16);
  return _process(cipher, padded);
}

/// AES 解密并去除 PKCS7 填充（填充非法时原样返回）；模式规则同 [aesEncryptBytes]。
Uint8List aesDecryptBytes(
  Uint8List data,
  Uint8List key,
  Uint8List? iv,
  String mode,
) {
  final BlockCipher cipher;
  if (mode == AesMode.cbc128Pkcs7Padding) {
    final finalIv = Uint8List(16)
      ..setRange(0, min(16, iv?.length ?? 0), iv ?? Uint8List(0));
    cipher = CBCBlockCipher(AESEngine())
      ..init(false, ParametersWithIV(KeyParameter(key), finalIv));
  } else {
    cipher = ECBBlockCipher(AESEngine())..init(false, KeyParameter(key));
  }
  return _pkcs7Unpad(_process(cipher, data));
}

Uint8List _process(BlockCipher cipher, Uint8List data) {
  final out = Uint8List(data.length);
  for (var off = 0; off < data.length; off += cipher.blockSize) {
    cipher.processBlock(data, off, out, off);
  }
  return out;
}

Uint8List _pkcs7Pad(Uint8List data, int bs) {
  final p = bs - data.length % bs;
  return Uint8List(data.length + p)
    ..setAll(0, data)
    ..fillRange(data.length, data.length + p, p);
}

Uint8List _pkcs7Unpad(Uint8List data) {
  if (data.isEmpty) return data;
  final p = data.last;
  if (p < 1 || p > 16 || p > data.length) return data;
  return Uint8List.sublistView(data, 0, data.length - p);
}

/// AES 加密：[text]、[key]、[iv] 均为 base64，返回 base64 密文；CBC 但没给 iv 时退回 ECB。失败返回空串。
String aesEncryptSync(String text, String key, String iv, String mode) {
  try {
    return base64.encode(
      aesEncryptBytes(
        b64Decode(text),
        b64Decode(key),
        iv.isEmpty ? null : b64Decode(iv),
        iv.isEmpty && mode == AesMode.cbc128Pkcs7Padding
            ? AesMode.ecb128NoPadding
            : mode,
      ),
    );
  } catch (_) {
    return '';
  }
}

/// AES 解密：[text]、[key]、[iv] 均为 base64，返回 UTF-8 明文（非法字节被替换）。失败返回空串。
String aesDecryptSync(String text, String key, String iv, String mode) {
  try {
    final bytes = aesDecryptBytes(
      b64Decode(text),
      b64Decode(key),
      iv.isEmpty ? null : b64Decode(iv),
      mode,
    );
    return utf8.decode([0x78, ...bytes], allowMalformed: true).substring(1);
  } catch (_) {
    return '';
  }
}

String _stripKey(String key) => key
    .replaceAll(_publicKeyStart, '')
    .replaceAll(_publicKeyEnd, '')
    .replaceAll(_privateKeyStart, '')
    .replaceAll(_privateKeyEnd, '')
    .replaceAll(RegExp(r'\s'), '');

/// 解析 PEM 或裸 base64 的 X.509 公钥。
RSAPublicKey parsePublicKey(String key) {
  final bytes = b64Decode(_stripKey(key));
  final parser = ASN1Parser(bytes);
  final top = parser.nextObject() as ASN1Sequence;
  final bitString = top.elements![1] as ASN1BitString;
  final pubParser = ASN1Parser(Uint8List.fromList(bitString.stringValues!));
  final pubSeq = pubParser.nextObject() as ASN1Sequence;
  final modulus = (pubSeq.elements![0] as ASN1Integer).integer!;
  final exponent = (pubSeq.elements![1] as ASN1Integer).integer!;
  return RSAPublicKey(modulus, exponent);
}

/// 解析 PEM 或裸 base64 的 PKCS#8 私钥。
RSAPrivateKey parsePrivateKey(String key) {
  final bytes = b64Decode(_stripKey(key));
  final parser = ASN1Parser(bytes);
  final top = parser.nextObject() as ASN1Sequence;
  ASN1Sequence pkSeq;
  if (top.elements!.length == 3 && top.elements![2] is ASN1OctetString) {
    final octet = top.elements![2] as ASN1OctetString;
    pkSeq = ASN1Parser(octet.valueBytes!).nextObject() as ASN1Sequence;
  } else {
    pkSeq = top;
  }
  final e = pkSeq.elements!;
  final modulus = (e[1] as ASN1Integer).integer!;
  final privateExponent = (e[3] as ASN1Integer).integer!;
  final p = (e[4] as ASN1Integer).integer!;
  final q = (e[5] as ASN1Integer).integer!;
  return RSAPrivateKey(modulus, privateExponent, p, q);
}

/// RSA 公钥加密。NoPadding 时输出左侧补零到模长，与原生端一致；其他填充一律按 OAEP（SHA-1）分块处理。
Uint8List rsaEncryptBytes(Uint8List data, String publicKey, String padding) {
  final key = parsePublicKey(publicKey);
  if (padding == RsaPadding.noPadding) {
    final engine = RSAEngine()
      ..init(true, PublicKeyParameter<RSAPublicKey>(key));
    final out = engine.process(data);
    final len = (key.modulus!.bitLength + 7) ~/ 8;
    if (out.length < len) return Uint8List(len)..setAll(len - out.length, out);
    return out;
  }
  final cipher = OAEPEncoding(RSAEngine())
    ..init(
      true,
      ParametersWithRandom(
        PublicKeyParameter<RSAPublicKey>(key),
        _secureRandom(),
      ),
    );
  return _processAsym(cipher, data);
}

/// RSA 私钥解密；填充规则同 [rsaEncryptBytes]。
Uint8List rsaDecryptBytes(Uint8List data, String privateKey, String padding) {
  final key = parsePrivateKey(privateKey);
  if (padding == RsaPadding.noPadding) {
    final engine = RSAEngine()
      ..init(false, PrivateKeyParameter<RSAPrivateKey>(key));
    return engine.process(data);
  }
  final cipher = OAEPEncoding(RSAEngine())
    ..init(false, PrivateKeyParameter<RSAPrivateKey>(key));
  return _processAsym(cipher, data);
}

Uint8List _processAsym(AsymmetricBlockCipher cipher, Uint8List data) {
  final out = BytesBuilder();
  for (var off = 0; off < data.length; off += cipher.inputBlockSize) {
    final end = min(off + cipher.inputBlockSize, data.length);
    out.add(cipher.process(Uint8List.sublistView(data, off, end)));
  }
  return out.toBytes();
}

SecureRandom _secureRandom() {
  final r = FortunaRandom();
  final rnd = Random.secure();
  r.seed(
    KeyParameter(
      Uint8List.fromList(List.generate(32, (_) => rnd.nextInt(256))),
    ),
  );
  return r;
}

/// RSA 加密：[text] 为 base64，返回 base64 密文；失败返回空串。
String rsaEncryptSync(String text, String key, String padding) {
  try {
    return base64.encode(rsaEncryptBytes(b64Decode(text), key, padding));
  } catch (_) {
    return '';
  }
}

/// RSA 解密：[text] 为 base64 密文，返回明文字符串；失败返回空串。
String rsaDecryptSync(String text, String key, String padding) {
  try {
    return utf8.decode(
      rsaDecryptBytes(b64Decode(text), key, padding),
      allowMalformed: true,
    );
  } catch (_) {
    return '';
  }
}

/// 生成 RSA 2048 密钥对，PEM 格式：X.509 公钥、PKCS#8 私钥。
Future<({String publicKey, String privateKey})> generateRsaKey() async {
  final gen = RSAKeyGenerator()
    ..init(
      ParametersWithRandom(
        RSAKeyGeneratorParameters(BigInt.from(65537), 2048, 64),
        _secureRandom(),
      ),
    );
  final pair = gen.generateKeyPair();
  final pub = pair.publicKey;
  final priv = pair.privateKey;

  final algSeq = ASN1Sequence()
    ..add(ASN1ObjectIdentifier.fromIdentifierString('1.2.840.113549.1.1.1'))
    ..add(ASN1Null());
  final pubKeySeq = ASN1Sequence()
    ..add(ASN1Integer(pub.modulus))
    ..add(ASN1Integer(pub.exponent));
  final pubBitString = ASN1BitString(stringValues: pubKeySeq.encode());
  final topPub = ASN1Sequence()
    ..add(algSeq)
    ..add(pubBitString);
  final pubB64 = base64.encode(topPub.encode());

  final p = priv.p!, q = priv.q!, d = priv.privateExponent!;
  final privSeq = ASN1Sequence()
    ..add(ASN1Integer(BigInt.zero))
    ..add(ASN1Integer(priv.modulus))
    ..add(ASN1Integer(pub.exponent))
    ..add(ASN1Integer(d))
    ..add(ASN1Integer(p))
    ..add(ASN1Integer(q))
    ..add(ASN1Integer(d % (p - BigInt.one)))
    ..add(ASN1Integer(d % (q - BigInt.one)))
    ..add(ASN1Integer(q.modInverse(p)));
  final algSeq2 = ASN1Sequence()
    ..add(ASN1ObjectIdentifier.fromIdentifierString('1.2.840.113549.1.1.1'))
    ..add(ASN1Null());
  final topPriv = ASN1Sequence()
    ..add(ASN1Integer(BigInt.zero))
    ..add(algSeq2)
    ..add(ASN1OctetString(octets: privSeq.encode()));
  final privB64 = base64.encode(topPriv.encode());

  String wrap(String s) {
    final sb = StringBuffer();
    for (var i = 0; i < s.length; i += 76) {
      sb.writeln(s.substring(i, min(i + 76, s.length)));
    }
    return sb.toString();
  }

  return (
    publicKey: '$_publicKeyStart\n${wrap(pubB64)}$_publicKeyEnd',
    privateKey: '$_privateKeyStart\n${wrap(privB64)}$_privateKeyEnd',
  );
}
