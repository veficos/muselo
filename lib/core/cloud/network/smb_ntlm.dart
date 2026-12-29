import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/api.dart' show KeyParameter;
import 'package:pointycastle/digests/md4.dart';
import 'package:pointycastle/macs/cmac.dart';

// SMB 客户端用到的密码学与认证编码：NTLMv2（MS-NLMP）、SPNEGO 包装（MS-SPNG / RFC 4178）、
// SMB 签名与 SP800-108 密钥派生（MS-SMB2 3.1.4）。只实现客户端需要的部分。

/// UTF-16LE 编码；NTLM 与 SMB2 线上的字符串都使用它。
Uint8List utf16le(String s) {
  final units = s.codeUnits;
  final out = Uint8List(units.length * 2);
  for (var i = 0; i < units.length; i++) {
    out[i * 2] = units[i] & 0xff;
    out[i * 2 + 1] = units[i] >> 8;
  }
  return out;
}

/// UTF-16LE 解码 [b] 的 [start, end) 区间，末尾落单的字节被忽略。
String fromUtf16le(List<int> b, [int start = 0, int? end]) {
  end ??= b.length;
  final units = <int>[];
  for (var i = start; i + 1 < end; i += 2) {
    units.add(b[i] | (b[i + 1] << 8));
  }
  return String.fromCharCodes(units);
}

Uint8List md4(List<int> data) => MD4Digest().process(Uint8List.fromList(data));

Uint8List hmacMd5(List<int> key, List<int> data) => Uint8List.fromList(crypto.Hmac(crypto.md5, key).convert(data).bytes);

Uint8List hmacSha256(List<int> key, List<int> data) => Uint8List.fromList(crypto.Hmac(crypto.sha256, key).convert(data).bytes);

/// AES-128-CMAC（RFC 4493），用于 SMB 3.x 签名。
Uint8List aesCmac(List<int> key, List<int> data) {
  final mac = CMac(AESEngine(), 128)..init(KeyParameter(Uint8List.fromList(key)));
  return mac.process(Uint8List.fromList(data));
}

/// RC4，用于 NTLM KEY_EXCH 时加密随机生成的会话密钥。
Uint8List rc4(List<int> key, List<int> data) {
  final s = List<int>.generate(256, (i) => i);
  var j = 0;
  for (var i = 0; i < 256; i++) {
    j = (j + s[i] + key[i % key.length]) & 0xff;
    final t = s[i];
    s[i] = s[j];
    s[j] = t;
  }
  final out = Uint8List(data.length);
  var i = 0;
  j = 0;
  for (var k = 0; k < data.length; k++) {
    i = (i + 1) & 0xff;
    j = (j + s[i]) & 0xff;
    final t = s[i];
    s[i] = s[j];
    s[j] = t;
    out[k] = data[k] ^ s[(s[i] + s[j]) & 0xff];
  }
  return out;
}

/// SP800-108 计数器模式 KDF（PRF = HMAC-SHA256，r = 32，L = 128），见 MS-SMB2 3.1.4.2。
/// [label] 与 [context] 需自带结尾的 0 字节（如 `SMB2AESCMAC\0`）；返回 16 字节密钥。
Uint8List smb3Kdf(List<int> key, List<int> label, List<int> context) {
  final input = BytesBuilder()
    ..add(const [0, 0, 0, 1])
    ..add(label)
    ..addByte(0)
    ..add(context)
    ..add(const [0, 0, 0, 128]);
  return Uint8List.sublistView(hmacSha256(key, input.takeBytes()), 0, 16);
}

/// SMB 3.0 / 3.0.2 的签名密钥。
Uint8List smb30SigningKey(List<int> sessionKey) => smb3Kdf(sessionKey, ascii.encode('SMB2AESCMAC\x00'), ascii.encode('SmbSign\x00'));

/// NTOWFv2：HMAC_MD5(MD4(UNICODE(密码)), UNICODE(大写(用户名) + 域))。
Uint8List ntowfV2(String password, String user, String domain) => hmacMd5(md4(utf16le(password)), utf16le(user.toUpperCase() + domain));

/// 当前时间的 FILETIME（自 1601 年起的 100 纳秒数）。
int fileTimeNow() => (DateTime.now().toUtc().millisecondsSinceEpoch + 11644473600000) * 10000;

// NTLM 协商标志（MS-NLMP 2.2.2.5）。
const ntlmUnicode = 0x00000001;
const ntlmRequestTarget = 0x00000004;
const ntlmSign = 0x00000010;
const ntlmNtlm = 0x00000200;
const ntlmAnonymous = 0x00000800;
const ntlmAlwaysSign = 0x00008000;
const ntlmExtendedSessionSecurity = 0x00080000;
const ntlmTargetInfo = 0x00800000;
const ntlm128 = 0x20000000;
const ntlmKeyExch = 0x40000000;
const ntlm56 = 0x80000000;

/// 客户端请求的协商标志；最终取与服务器 CHALLENGE 中标志的交集。
const _ntlmClientFlags =
    ntlmUnicode | ntlmRequestTarget | ntlmSign | ntlmNtlm | ntlmAlwaysSign | ntlmExtendedSessionSecurity | ntlmTargetInfo | ntlm128 | ntlmKeyExch | ntlm56;

const _ntlmSignature = [0x4e, 0x54, 0x4c, 0x4d, 0x53, 0x53, 0x50, 0x00]; // "NTLMSSP\0"

/// NTLM NEGOTIATE_MESSAGE（不带 Version、域名与工作站名）。
Uint8List ntlmNegotiateMessage() {
  final b = ByteData(32);
  for (var i = 0; i < 8; i++) {
    b.setUint8(i, _ntlmSignature[i]);
  }
  b.setUint32(8, 1, Endian.little);
  b.setUint32(12, _ntlmClientFlags, Endian.little);
  // DomainNameFields 与 WorkstationFields 长度为 0，偏移指向消息末尾。
  b.setUint32(20, 32, Endian.little);
  b.setUint32(28, 32, Endian.little);
  return b.buffer.asUint8List();
}

/// 服务器 CHALLENGE_MESSAGE 中客户端需要的部分。
class NtlmChallenge {
  final int flags;
  final Uint8List serverChallenge;
  final Uint8List targetInfo;
  const NtlmChallenge(this.flags, this.serverChallenge, this.targetInfo);

  /// 解析 CHALLENGE_MESSAGE；格式不对时返回 null。
  static NtlmChallenge? parse(List<int> msg) {
    if (msg.length < 48) return null;
    for (var i = 0; i < 8; i++) {
      if (msg[i] != _ntlmSignature[i]) return null;
    }
    final b = ByteData.sublistView(Uint8List.fromList(msg));
    if (b.getUint32(8, Endian.little) != 2) return null;
    final flags = b.getUint32(20, Endian.little);
    final challenge = Uint8List.fromList(msg.sublist(24, 32));
    var info = Uint8List(0);
    final infoLen = b.getUint16(40, Endian.little), infoOff = b.getUint32(44, Endian.little);
    if (infoLen > 0 && infoOff + infoLen <= msg.length) info = Uint8List.fromList(msg.sublist(infoOff, infoOff + infoLen));
    return NtlmChallenge(flags, challenge, info);
  }

  /// TargetInfo 中的 MsvAvTimestamp（AvId 7）；没有时返回 null。
  int? get timestamp {
    final b = ByteData.sublistView(targetInfo);
    var p = 0;
    while (p + 4 <= targetInfo.length) {
      final id = b.getUint16(p, Endian.little), len = b.getUint16(p + 2, Endian.little);
      if (id == 0) break;
      if (id == 7 && len == 8 && p + 12 <= targetInfo.length) return b.getUint64(p + 4, Endian.little);
      p += 4 + len;
    }
    return null;
  }
}

/// NTLMv2 计算结果：NTProofStr、NT / LM 响应与会话基础密钥。
class NtlmV2Response {
  final Uint8List ntProofStr;
  final Uint8List ntResponse;
  final Uint8List lmResponse;
  final Uint8List sessionBaseKey;
  const NtlmV2Response(this.ntProofStr, this.ntResponse, this.lmResponse, this.sessionBaseKey);
}

/// 按 MS-NLMP 3.3.2 计算 NTLMv2 响应。[targetInfo] 原样作为 ServerName 放进 temp。
NtlmV2Response computeNtlmV2({
  required Uint8List responseKeyNt,
  required List<int> serverChallenge,
  required List<int> clientChallenge,
  required int time,
  required List<int> targetInfo,
}) {
  final ts = ByteData(8)..setUint64(0, time, Endian.little);
  final temp = BytesBuilder()
    ..add(const [1, 1, 0, 0, 0, 0, 0, 0])
    ..add(ts.buffer.asUint8List())
    ..add(clientChallenge)
    ..add(const [0, 0, 0, 0])
    ..add(targetInfo)
    ..add(const [0, 0, 0, 0]);
  final tempBytes = temp.takeBytes();
  final proof = hmacMd5(responseKeyNt, [...serverChallenge, ...tempBytes]);
  final lm = Uint8List.fromList([...hmacMd5(responseKeyNt, [...serverChallenge, ...clientChallenge]), ...clientChallenge]);
  return NtlmV2Response(proof, Uint8List.fromList([...proof, ...tempBytes]), lm, hmacMd5(responseKeyNt, proof));
}

/// AUTHENTICATE_MESSAGE 及导出的会话密钥。
class NtlmAuthResult {
  final Uint8List message;

  /// ExportedSessionKey；匿名登录时为 null（无法签名）。
  final Uint8List? sessionKey;
  const NtlmAuthResult(this.message, this.sessionKey);
}

/// 生成 AUTHENTICATE_MESSAGE。[user] 为空表示匿名登录；不计算 MIC。
///
/// 时间戳优先使用服务器 TargetInfo 中的值；协商了 KEY_EXCH 时随机生成会话密钥并用 RC4 加密发送。
NtlmAuthResult ntlmAuthenticateMessage(
  NtlmChallenge challenge, {
  required String user,
  required String password,
  required String domain,
  String workstation = '',
  Random? random,
}) {
  final rnd = random ?? Random.secure();
  Uint8List bytes(int n) => Uint8List.fromList(List.generate(n, (_) => rnd.nextInt(256)));
  final anonymous = user.isEmpty;
  var flags = _ntlmClientFlags & challenge.flags;
  flags |= ntlmUnicode | ntlmNtlm;
  Uint8List lm, nt, encKey = Uint8List(0);
  Uint8List? exported;
  if (anonymous) {
    flags |= ntlmAnonymous;
    flags &= ~ntlmKeyExch;
    lm = Uint8List(1);
    nt = Uint8List(0);
  } else {
    final serverTime = challenge.timestamp;
    final r = computeNtlmV2(
      responseKeyNt: ntowfV2(password, user, domain),
      serverChallenge: challenge.serverChallenge,
      clientChallenge: bytes(8),
      time: serverTime ?? fileTimeNow(),
      targetInfo: challenge.targetInfo,
    );
    nt = r.ntResponse;
    // 服务器提供了时间戳时，按规范以 24 个零字节代替 LMv2 响应。
    lm = serverTime != null ? Uint8List(24) : r.lmResponse;
    if (flags & ntlmKeyExch != 0) {
      exported = bytes(16);
      encKey = rc4(r.sessionBaseKey, exported);
    } else {
      exported = r.sessionBaseKey;
    }
  }
  final fields = [lm, nt, utf16le(domain), utf16le(user), utf16le(workstation), encKey];
  const headerLen = 64;
  final total = headerLen + fields.fold<int>(0, (s, f) => s + f.length);
  final out = Uint8List(total);
  final b = ByteData.sublistView(out);
  out.setRange(0, 8, _ntlmSignature);
  b.setUint32(8, 3, Endian.little);
  var off = headerLen;
  for (var i = 0; i < fields.length; i++) {
    final f = fields[i];
    final pos = 12 + i * 8;
    b.setUint16(pos, f.length, Endian.little);
    b.setUint16(pos + 2, f.length, Endian.little);
    b.setUint32(pos + 4, off, Endian.little);
    out.setRange(off, off + f.length, f);
    off += f.length;
  }
  b.setUint32(60, flags, Endian.little);
  return NtlmAuthResult(out, exported);
}

// ---- SPNEGO（DER 编码）----

/// SPNEGO 与 NTLMSSP 的 OID（含 DER 标签与长度）。
const _oidSpnego = [0x06, 0x06, 0x2b, 0x06, 0x01, 0x05, 0x05, 0x02];
const _oidNtlmssp = [0x06, 0x0a, 0x2b, 0x06, 0x01, 0x04, 0x01, 0x82, 0x37, 0x02, 0x02, 0x0a];

/// DER 长度编码（最多 3 字节长度）。
List<int> derLength(int n) {
  if (n < 0x80) return [n];
  if (n < 0x100) return [0x81, n];
  if (n < 0x10000) return [0x82, n >> 8, n & 0xff];
  return [0x83, n >> 16, (n >> 8) & 0xff, n & 0xff];
}

List<int> _tlv(int tag, List<int> value) => [tag, ...derLength(value.length), ...value];

/// 用 GSS-API InitialContextToken 包装的 NegTokenInit，只声明 NTLMSSP 一种机制。
Uint8List spnegoInit(List<int> ntlmToken) {
  final mechTypes = _tlv(0xa0, _tlv(0x30, _oidNtlmssp));
  final mechToken = _tlv(0xa2, _tlv(0x04, ntlmToken));
  final negTokenInit = _tlv(0xa0, _tlv(0x30, [...mechTypes, ...mechToken]));
  return Uint8List.fromList(_tlv(0x60, [..._oidSpnego, ...negTokenInit]));
}

/// NegTokenResp，只携带 responseToken。
Uint8List spnegoResponse(List<int> ntlmToken) => Uint8List.fromList(_tlv(0xa1, _tlv(0x30, _tlv(0xa2, _tlv(0x04, ntlmToken)))));

/// 服务器的 SPNEGO 应答：协商状态与其中的 NTLM 令牌。
class SpnegoReply {
  /// negState：0 accept-completed，1 accept-incomplete，2 reject；null 表示未给出。
  final int? state;
  final Uint8List? token;
  const SpnegoReply(this.state, this.token);
}

/// 解析服务器的 NegTokenResp；也接受未经包装的裸 NTLMSSP 令牌。
SpnegoReply parseSpnegoReply(List<int> blob) {
  if (blob.length >= 8 && _startsWithNtlm(blob)) return SpnegoReply(null, Uint8List.fromList(blob));
  int? state;
  Uint8List? token;
  // 递归遍历构造类型的 TLV，取 [0] negState 与 [2] responseToken。
  void walk(int start, int end, int parentTag) {
    var p = start;
    while (p + 2 <= end) {
      final tag = blob[p];
      var len = blob[p + 1];
      var h = 2;
      if (len & 0x80 != 0) {
        final n = len & 0x7f;
        if (n == 0 || n > 3 || p + 2 + n > end) return;
        len = 0;
        for (var i = 0; i < n; i++) {
          len = (len << 8) | blob[p + 2 + i];
        }
        h += n;
      }
      final vs = p + h, ve = vs + len;
      if (ve > end) return;
      if (tag == 0x0a && parentTag == 0xa0 && len == 1) state = blob[vs];
      if (tag == 0x04 && parentTag == 0xa2) token = Uint8List.fromList(blob.sublist(vs, ve));
      if (tag & 0x20 != 0) walk(vs, ve, tag);
      p = ve;
    }
  }

  walk(0, blob.length, 0);
  return SpnegoReply(state, token);
}

bool _startsWithNtlm(List<int> b) {
  for (var i = 0; i < 8; i++) {
    if (b[i] != _ntlmSignature[i]) return false;
  }
  return true;
}
