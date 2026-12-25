import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/network/smb_ntlm.dart';
import 'package:muselo/core/cloud/network/smb_proto.dart';

// SMB 客户端底层测试：NTLMv2 认证（对照 MS-NLMP 官方测试向量）、SPNEGO 封装与 SMB2 报文编解码。

Uint8List hex(String s) {
  s = s.replaceAll(' ', '');
  return Uint8List.fromList([for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);
}

String toHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('MS-NLMP 4.2.4 NTLMv2 测试向量', () {
    // 规范给定的输入：用户 "User"、域 "Domain"、密码 "Password"，服务器质询 0123456789abcdef，
    // 客户端质询为 8 个 0xaa，时间戳为 0。
    final serverChallenge = hex('0123456789abcdef');
    final clientChallenge = hex('aaaaaaaaaaaaaaaa');
    // TargetInfo 依次为 MsvAvNbDomainName "Domain"、MsvAvNbComputerName "Server"、MsvAvEOL。
    final targetInfo = Uint8List.fromList([
      ...[2, 0, 12, 0], ...utf16le('Domain'), //
      ...[1, 0, 12, 0], ...utf16le('Server'),
      ...[0, 0, 0, 0],
    ]);

    test('NTOWFv2', () {
      expect(toHex(ntowfV2('Password', 'User', 'Domain')), '0c868a403bfd7a93a3001ef22ef02e3f');
    });

    test('NTProofStr、LMv2、SessionBaseKey 与 KEY_EXCH 加密密钥', () {
      final r = computeNtlmV2(
        responseKeyNt: ntowfV2('Password', 'User', 'Domain'),
        serverChallenge: serverChallenge,
        clientChallenge: clientChallenge,
        time: 0,
        targetInfo: targetInfo,
      );
      expect(toHex(r.ntProofStr), '68cd0ab851e51c96aabc927bebef6a1c');
      expect(toHex(r.lmResponse), '86c35097ac9cec102554764a57cccc19aaaaaaaaaaaaaaaa');
      expect(toHex(r.sessionBaseKey), '8de40ccadbc14a82f15cb0ad0de95ca3');
      expect(toHex(rc4(r.sessionBaseKey, Uint8List(16)..fillRange(0, 16, 0x55))), 'c5dad2544fc9799094ce1ce90bc9d03e');
      // NTProofStr 之后的 temp 结构：版本 1/1、6 字节 0、时间戳、客户端质询、4 字节 0、TargetInfo、4 字节 0。
      expect(r.ntResponse.length, 16 + 28 + targetInfo.length + 4);
      expect(r.ntResponse.sublist(16, 18), [1, 1]);
    });
  });

  group('NTLM 消息', () {
    Uint8List challengeMessage({int flags = 0xe2898215, List<int>? info}) {
      info ??= [7, 0, 8, 0, 1, 2, 3, 4, 5, 6, 7, 8, 0, 0, 0, 0];
      final b = ByteData(48 + info.length);
      final out = b.buffer.asUint8List();
      out.setRange(0, 8, ascii.encode('NTLMSSP\x00'));
      b.setUint32(8, 2, Endian.little);
      b.setUint32(20, flags, Endian.little);
      out.setRange(24, 32, [1, 2, 3, 4, 5, 6, 7, 8]);
      b.setUint16(40, info.length, Endian.little);
      b.setUint16(42, info.length, Endian.little);
      b.setUint32(44, 48, Endian.little);
      out.setRange(48, 48 + info.length, info);
      return out;
    }

    test('NEGOTIATE 消息头', () {
      final m = ntlmNegotiateMessage();
      expect(ascii.decode(m.sublist(0, 7)), 'NTLMSSP');
      expect(ByteData.sublistView(m).getUint32(8, Endian.little), 1);
    });

    test('解析 CHALLENGE 与时间戳', () {
      final c = NtlmChallenge.parse(challengeMessage())!;
      expect(c.serverChallenge, [1, 2, 3, 4, 5, 6, 7, 8]);
      expect(c.timestamp, 0x0807060504030201);
      expect(c.flags & ntlmKeyExch, isNot(0));
      expect(NtlmChallenge.parse([1, 2, 3]), isNull);
    });

    test('AUTHENTICATE：字段偏移、Z(24) LM 与 KEY_EXCH', () {
      final c = NtlmChallenge.parse(challengeMessage())!;
      final a = ntlmAuthenticateMessage(c, user: 'bob', password: 'pw', domain: 'D', random: Random(1));
      final b = ByteData.sublistView(a.message);
      expect(b.getUint32(8, Endian.little), 3);
      Uint8List field(int pos) {
        final len = b.getUint16(pos, Endian.little), off = b.getUint32(pos + 4, Endian.little);
        return a.message.sublist(off, off + len);
      }

      expect(field(12), Uint8List(24)); // 质询带 MsvAvTimestamp 时，LM 响应必须是 24 字节 0
      expect(fromUtf16le(field(28)), 'D');
      expect(fromUtf16le(field(36)), 'bob');
      expect(field(52).length, 16);
      expect(a.sessionKey!.length, 16);
      expect(b.getUint32(60, Endian.little) & ntlmKeyExch, isNot(0));
    });

    test('匿名 AUTHENTICATE', () {
      final c = NtlmChallenge.parse(challengeMessage())!;
      final a = ntlmAuthenticateMessage(c, user: '', password: '', domain: '');
      final b = ByteData.sublistView(a.message);
      expect(a.sessionKey, isNull);
      expect(b.getUint16(12, Endian.little), 1);
      expect(b.getUint16(20, Endian.little), 0);
      expect(b.getUint32(60, Endian.little) & ntlmAnonymous, isNot(0));
    });
  });

  group('SPNEGO', () {
    test('NegTokenInit 结构', () {
      final t = spnegoInit([1, 2, 3]);
      expect(t[0], 0x60);
      expect(t[1], t.length - 2);
      expect(toHex(t), contains('2b0601050502')); // SPNEGO 的 OID
      expect(toHex(t), contains('2b06010401823702020a')); // NTLMSSP 的 OID
      expect(toHex(t).endsWith('0403010203'), isTrue);
    });

    test('长令牌使用长格式长度', () {
      expect(derLength(0x7f), [0x7f]);
      expect(derLength(0x80), [0x81, 0x80]);
      expect(derLength(0x1234), [0x82, 0x12, 0x34]);
      final t = spnegoResponse(List.filled(300, 7));
      final r = parseSpnegoReply(t);
      expect(r.token, List.filled(300, 7));
    });

    test('解析 NegTokenResp 的 negState 与 responseToken', () {
      // DER 结构：a1 { 30 { a0 { 0a 01 01 } a1 { 06 NTLMSSP OID } a2 { 04 'NTLMSSP\0' } } }
      final token = [...ascii.encode('NTLMSSP\x00')];
      final oid = hex('060a2b06010401823702020a');
      final inner = [0xa0, 3, 0x0a, 1, 1, 0xa1, oid.length, ...oid, 0xa2, token.length + 2, 0x04, token.length, ...token];
      final blob = [0xa1, inner.length + 2, 0x30, inner.length, ...inner];
      final r = parseSpnegoReply(blob);
      expect(r.state, 1);
      expect(r.token, token);
      expect(parseSpnegoReply([0xa1, 7, 0x30, 5, 0xa0, 3, 0x0a, 1, 2]).state, 2);
      // 没有 SPNEGO 包装的裸 NTLMSSP 令牌原样返回。
      expect(parseSpnegoReply(token).token, token);
    });
  });

  group('签名密钥', () {
    test('AES-CMAC（RFC 4493 示例）', () {
      final k = hex('2b7e151628aed2a6abf7158809cf4f3c');
      expect(toHex(aesCmac(k, [])), 'bb1d6929e95937287fa37d129b756746');
      expect(toHex(aesCmac(k, hex('6bc1bee22e409f96e93d7e117393172a'))), '070a16b46b4d4144f79bdd9dd04a287c');
    });

    test('SMB 3.0 签名密钥（微软 Open Specifications 博客“anatomy of signing and cryptographic keys”示例）', () {
      expect(toHex(smb30SigningKey(hex('7CD451825D0450D235424E44BA6E78CC'))), '0b7e9c5cac36c0f6ea9ab275298cedce');
      expect(toHex(smb30SigningKey(hex('4E01A2B313BCF660CC250BEF021AEDE6'))), 'ba1a17dbbfec349bca105563d598952f');
    });

    test('SMB 3.0 KDF 输入布局', () {
      final key = hex('000102030405060708090a0b0c0d0e0f');
      final expected = hmacSha256(key, [0, 0, 0, 1, ...ascii.encode('SMB2AESCMAC\x00'), 0, ...ascii.encode('SmbSign\x00'), 0, 0, 0, 128]).sublist(0, 16);
      expect(smb30SigningKey(key), expected);
    });
  });

  group('SMB2 编解码', () {
    test('请求头往返', () {
      final h = smb2Header(command: smb2Read, messageId: 42, creditCharge: 3, creditRequest: 8, treeId: 5, sessionId: 0x1122334455667788);
      final r = Smb2Response.parse(h)!;
      expect(r.command, smb2Read);
      expect(r.messageId, 42);
      expect(r.creditResponse, 8);
      expect(r.treeId, 5);
      expect(r.sessionId, 0x1122334455667788);
      expect(ByteData.sublistView(h).getUint16(6, Endian.little), 3);
      expect(Smb2Response.parse(Uint8List(64)), isNull);
    });

    test('FileDirectoryInformation 解析', () {
      Uint8List entry(String name, int size, int attrs, bool last) {
        final n = utf16le(name);
        final len = (64 + n.length + 7) & ~7;
        final b = ByteData(len);
        b.setUint32(0, last ? 0 : len, Endian.little);
        b.setUint64(40, size, Endian.little);
        b.setUint32(56, attrs, Endian.little);
        b.setUint32(60, n.length, Endian.little);
        b.buffer.asUint8List().setRange(64, 64 + n.length, n);
        return b.buffer.asUint8List();
      }

      final buf = Uint8List.fromList([...entry('.', 0, 0x10, false), ...entry('歌曲.flac', 123456789012, 0x20, false), ...entry('专辑', 0, 0x10, true)]);
      final list = parseFileDirectoryInformation(buf);
      expect(list.map((e) => e.name), ['.', '歌曲.flac', '专辑']);
      expect(list[1].size, 123456789012);
      expect(list[1].isDir, isFalse);
      expect(list[2].isDir, isTrue);
    });

    test('状态码名称', () {
      expect(ntStatusName(statusLogonFailure), 'STATUS_LOGON_FAILURE');
      expect(ntStatusName(0xC0001234), 'NTSTATUS 0xC0001234');
      expect(isLogonFailureStatus(statusAccessDenied), isTrue);
      expect(isLogonFailureStatus(0xC0000034), isFalse);
    });

    test('UTF-16LE 往返', () {
      expect(fromUtf16le(utf16le('A\\音乐')), 'A\\音乐');
      expect(utf16le('A'), [0x41, 0]);
    });
  });
}
