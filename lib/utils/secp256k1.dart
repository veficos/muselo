import 'dart:typed_data';

import 'package:crypto/crypto.dart' show Hmac, sha256;

/// secp256k1 的最小实现：由私钥求公钥、确定性 ECDSA 签名（RFC 6979，HMAC-SHA256，低 S）。
/// 只用于阿里云盘网页版的设备密钥；刻意不引入完整加密库（pointycastle 的曲线实现会经算法注册表
/// 把全部算法编进二进制，约 900 KB）。签名不是常数时间实现——可以接受，因为私钥只是本机生成的设备会话密钥。
class Secp256k1 {
  Secp256k1._();

  static final p = BigInt.parse('fffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffc2f', radix: 16);
  static final n = BigInt.parse('fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141', radix: 16);
  static final _gx = BigInt.parse('79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798', radix: 16);
  static final _gy = BigInt.parse('483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8', radix: 16);

  /// 未压缩格式的公钥 04‖x‖y（65 字节）。
  static Uint8List publicKey(BigInt d) {
    final (x, y) = _mul(d, _gx, _gy);
    return Uint8List.fromList([4, ..._bytes32(x), ..._bytes32(y)]);
  }

  /// 对 32 字节摘要签名，返回 (r, s)；s 已规范为低 S。
  static (BigInt, BigInt) sign(BigInt d, Uint8List digest) {
    final e = _int(digest) % n;
    final x = _bytes32(d), h = _bytes32(e);
    var v = Uint8List(32)..fillRange(0, 32, 1);
    var k = Uint8List(32);
    List<int> mac(Uint8List key, List<int> data) => Hmac(sha256, key).convert(data).bytes;
    k = Uint8List.fromList(mac(k, [...v, 0, ...x, ...h]));
    v = Uint8List.fromList(mac(k, v));
    k = Uint8List.fromList(mac(k, [...v, 1, ...x, ...h]));
    v = Uint8List.fromList(mac(k, v));
    while (true) {
      v = Uint8List.fromList(mac(k, v));
      final kk = _int(v);
      if (kk > BigInt.zero && kk < n) {
        final (rx, _) = _mul(kk, _gx, _gy);
        final r = rx % n;
        if (r != BigInt.zero) {
          var s = (kk.modInverse(n) * (e + r * d)) % n;
          if (s != BigInt.zero) {
            if (s > n >> 1) s = n - s;
            return (r, s);
          }
        }
      }
      k = Uint8List.fromList(mac(k, [...v, 0]));
      v = Uint8List.fromList(mac(k, v));
    }
  }

  // ---- 雅可比坐标下的点运算（曲线参数 a = 0），无穷远点用 z == 0 表示 ----

  static (BigInt, BigInt) _mul(BigInt k, BigInt x, BigInt y) {
    var rx = BigInt.zero, ry = BigInt.one, rz = BigInt.zero;
    var qx = x, qy = y, qz = BigInt.one;
    for (var i = 0; i < k.bitLength; i++) {
      if ((k >> i) & BigInt.one == BigInt.one) (rx, ry, rz) = _add(rx, ry, rz, qx, qy, qz);
      (qx, qy, qz) = _double(qx, qy, qz);
    }
    final zi = rz.modInverse(p), zi2 = zi * zi % p;
    return (rx * zi2 % p, ry * zi2 % p * zi % p);
  }

  static (BigInt, BigInt, BigInt) _double(BigInt x, BigInt y, BigInt z) {
    if (z == BigInt.zero || y == BigInt.zero) return (BigInt.zero, BigInt.one, BigInt.zero);
    final yy = y * y % p;
    final s = BigInt.from(4) * x * yy % p;
    final m = BigInt.from(3) * x * x % p;
    final nx = (m * m - BigInt.two * s) % p;
    final ny = (m * (s - nx) - BigInt.from(8) * yy * yy) % p;
    return (nx, ny, BigInt.two * y * z % p);
  }

  static (BigInt, BigInt, BigInt) _add(BigInt x1, BigInt y1, BigInt z1, BigInt x2, BigInt y2, BigInt z2) {
    if (z1 == BigInt.zero) return (x2, y2, z2);
    if (z2 == BigInt.zero) return (x1, y1, z1);
    final z1z1 = z1 * z1 % p, z2z2 = z2 * z2 % p;
    final u1 = x1 * z2z2 % p, u2 = x2 * z1z1 % p;
    final s1 = y1 * z2 * z2z2 % p, s2 = y2 * z1 * z1z1 % p;
    if (u1 == u2) return s1 == s2 ? _double(x1, y1, z1) : (BigInt.zero, BigInt.one, BigInt.zero);
    final h = (u2 - u1) % p, r = (s2 - s1) % p;
    final hh = h * h % p, hhh = h * hh % p, v = u1 * hh % p;
    final x3 = (r * r - hhh - BigInt.two * v) % p;
    final y3 = (r * (v - x3) - s1 * hhh) % p;
    return (x3, y3, z1 * z2 % p * h % p);
  }

  static BigInt _int(List<int> bytes) => bytes.fold(BigInt.zero, (v, b) => (v << 8) | BigInt.from(b));

  static List<int> _bytes32(BigInt v) {
    final out = Uint8List(32);
    var t = v;
    for (var i = 31; i >= 0; i--) {
      out[i] = (t & BigInt.from(0xff)).toInt();
      t >>= 8;
    }
    return out;
  }
}
