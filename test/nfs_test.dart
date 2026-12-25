import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/models.dart';
import 'package:muselo/core/cloud/network/nfs.dart';
import 'package:muselo/core/cloud/network/nfs_rpc.dart';
import 'package:muselo/core/cloud/network/nfs_xdr.dart';

// NFS 客户端底层编解码测试：XDR、ONC RPC 报文与记录标记、NFSv3 应答解析和错误文案。

/// 按 RFC 1813 的字段顺序写一个 fattr3，固定 84 字节。
void writeFattr3(XdrWriter w, {required int type, required int size, int fileId = 1}) {
  w
    ..uint32(type)
    ..uint32(0x1a4) // mode：0644
    ..uint32(1) // nlink
    ..uint32(1000) // uid
    ..uint32(1000) // gid
    ..uint64(size)
    ..uint64(size) // used
    ..uint32(0) // rdev：specdata1、specdata2
    ..uint32(0)
    ..uint64(7) // fsid
    ..uint64(fileId)
    ..uint32(1700000000) // atime：秒、纳秒
    ..uint32(0)
    ..uint32(1700000001) // mtime：秒、纳秒
    ..uint32(0)
    ..uint32(1700000002) // ctime：秒、纳秒
    ..uint32(0);
}

void main() {
  group('XDR', () {
    test('整数与 64 位 hyper 往返', () {
      final w = XdrWriter()
        ..uint32(0)
        ..uint32(0xffffffff)
        ..int32(-2)
        ..uint64(0x123456789abcdef0)
        ..uint64(0x7fffffffffffffff)
        ..uint64(5 << 32)
        ..boolean(true)
        ..boolean(false);
      final bytes = w.takeBytes();
      expect(bytes.length, 4 * 3 + 8 * 3 + 4 * 2);
      expect(bytes.sublist(12, 20), [0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0]);
      final r = XdrReader(bytes);
      expect(r.uint32(), 0);
      expect(r.uint32(), 0xffffffff);
      expect(r.int32(), -2);
      expect(r.uint64(), 0x123456789abcdef0);
      expect(r.uint64(), 0x7fffffffffffffff);
      expect(r.uint64(), 5 << 32);
      expect(r.boolean(), isTrue);
      expect(r.boolean(), isFalse);
      expect(r.remaining, 0);
    });

    test('opaque 补齐到 4 字节', () {
      for (var n = 0; n <= 9; n++) {
        final data = List<int>.generate(n, (i) => i + 1);
        final bytes = (XdrWriter()..opaque(data)).takeBytes();
        final padded = (n + 3) ~/ 4 * 4;
        expect(bytes.length, 4 + padded, reason: 'n=$n');
        expect(bytes.sublist(4 + n), everyElement(0), reason: '补齐字节必须为 0');
        final r = XdrReader(bytes);
        expect(r.opaque(), data);
        expect(r.remaining, 0);
      }
      final fixed = (XdrWriter()..fixedOpaque([9, 8, 7, 6, 5])).takeBytes();
      expect(fixed, [9, 8, 7, 6, 5, 0, 0, 0]);
      expect(XdrReader(fixed).fixedOpaque(5), [9, 8, 7, 6, 5]);
    });

    test('字符串按 UTF-8 编码', () {
      const s = 'ünïcode 音乐.flac';
      final bytes = (XdrWriter()
            ..string(s)
            ..string(''))
          .takeBytes();
      expect(bytes.length % 4, 0);
      final r = XdrReader(bytes);
      expect(r.string(), s);
      expect(r.string(), '');
    });

    test('截断或超长数据报错', () {
      expect(() => XdrReader(Uint8List(3)).uint32(), throwsA(isA<XdrException>()));
      final bytes = (XdrWriter()..opaque([1, 2, 3, 4, 5])).takeBytes();
      expect(() => XdrReader(Uint8List.sublistView(bytes, 0, 9)).opaque(), throwsA(isA<XdrException>()));
      expect(() => XdrReader(bytes).opaque(4), throwsA(isA<XdrException>()));
      expect(() => XdrReader((XdrWriter()..uint32(2)).takeBytes()).boolean(), throwsA(isA<XdrException>()));
    });
  });

  group('ONC RPC', () {
    test('CALL 头与 AUTH_SYS 凭据', () {
      final args = (XdrWriter()..string('/srv')).takeBytes();
      final msg = encodeRpcCall(xid: 0x01020304, prog: 100005, vers: 3, proc: 1, auth: const RpcAuthSys(uid: 1000, gid: 100, stamp: 42), args: args);
      final r = XdrReader(msg);
      expect(r.uint32(), 0x01020304);
      expect(r.uint32(), 0); // msg_type = CALL
      expect(r.uint32(), 2); // RPC 版本
      expect(r.uint32(), 100005);
      expect(r.uint32(), 3);
      expect(r.uint32(), 1);
      expect(r.uint32(), authSys);
      final cred = XdrReader(r.opaque(400));
      expect(cred.uint32(), 42);
      expect(cred.string(), 'muselo');
      expect(cred.uint32(), 1000);
      expect(cred.uint32(), 100);
      expect(cred.uint32(), 0); // 附加 gids 数组长度
      expect(cred.remaining, 0);
      expect(r.uint32(), authNone);
      expect(r.opaque(), isEmpty);
      expect(r.string(), '/srv');
      expect(r.remaining, 0);

      final none = XdrReader(encodeRpcCall(xid: 7, prog: 100000, vers: 2, proc: 3));
      none.skip(24);
      expect([none.uint32(), none.uint32(), none.uint32(), none.uint32()], [authNone, 0, authNone, 0]);
    });

    Uint8List reply(int xid, void Function(XdrWriter w) body) {
      final w = XdrWriter()
        ..uint32(xid)
        ..uint32(1);
      body(w);
      return w.takeBytes();
    }

    test('解析 REPLY：成功、拒绝与认证错误', () {
      final ok = reply(5, (w) => w
        ..uint32(0)
        ..uint32(0)
        ..opaque(const [])
        ..uint32(0)
        ..uint32(2049));
      expect(decodeRpcReply(ok, expectXid: 5).uint32(), 2049);
      expect(() => decodeRpcReply(ok, expectXid: 6), throwsA(isA<CloudException>()));

      final progUnavail = reply(1, (w) => w
        ..uint32(0)
        ..uint32(0)
        ..opaque(const [])
        ..uint32(1));
      expect(() => decodeRpcReply(progUnavail), throwsA(isA<CloudException>().having((e) => e.message, 'message', contains('program unavailable'))));

      final tooWeak = reply(1, (w) => w
        ..uint32(1)
        ..uint32(1)
        ..uint32(5));
      expect(() => decodeRpcReply(tooWeak), throwsA(isA<CloudException>().having((e) => e.message, 'message', contains('insecure'))));
    });

    test('记录标记：多片段编码与任意切分解码', () {
      final payload = List<int>.generate(10, (i) => i);
      final framed = encodeRecord(payload, maxFragment: 4);
      expect(framed, [
        0, 0, 0, 4, 0, 1, 2, 3, //
        0, 0, 0, 4, 4, 5, 6, 7, //
        0x80, 0, 0, 2, 8, 9,
      ]);
      expect(encodeRecord(const []), [0x80, 0, 0, 0]);

      final second = encodeRecord([0xaa, 0xbb, 0xcc]);
      final stream = [...framed, ...second];

      // 逐字节喂入解码器。
      final d1 = RecordDecoder();
      final got = <Uint8List>[];
      for (final b in stream) {
        got.addAll(d1.add([b]));
      }
      expect(got, [payload, [0xaa, 0xbb, 0xcc]]);

      // 一次性整体喂入。
      expect(RecordDecoder().add(stream), [payload, [0xaa, 0xbb, 0xcc]]);

      // 数据不完整时不产出记录。
      final d2 = RecordDecoder();
      expect(d2.add(stream.sublist(0, 13)), isEmpty);
      expect(d2.add(stream.sublist(13)), hasLength(2));

      // 长度为 0 的末片段同样能结束一条记录。
      expect(RecordDecoder().add([0, 0, 0, 1, 7, 0x80, 0, 0, 0]), [
        [7],
      ]);
    });

    test('记录过大报错', () {
      expect(() => RecordDecoder(maxRecord: 8).add([0x80, 0, 0, 9]), throwsA(isA<CloudException>()));
    });
  });

  group('NFSv3', () {
    test('fattr3 恰好 84 字节', () {
      final w = XdrWriter();
      writeFattr3(w, type: nf3Reg, size: 5 << 30, fileId: 99);
      final bytes = w.takeBytes();
      expect(bytes.length, 84);
      final r = XdrReader(bytes);
      final a = readFattr3(r);
      expect(r.remaining, 0);
      expect(a.type, nf3Reg);
      expect(a.size, 5 << 30);
      expect(a.fileId, 99);
      expect(a.mtimeSeconds, 1700000001);
    });

    test('解析 READDIRPLUS 应答', () {
      final w = XdrWriter()
        ..uint32(0) // 状态 NFS3_OK
        ..boolean(true);
      writeFattr3(w, type: nf3Dir, size: 4096, fileId: 2);
      w.fixedOpaque([1, 2, 3, 4, 5, 6, 7, 8]);
      // 条目 "."：只有属性，没有句柄
      w
        ..boolean(true)
        ..uint64(2)
        ..string('.')
        ..uint64(1)
        ..boolean(true);
      writeFattr3(w, type: nf3Dir, size: 4096, fileId: 2);
      w.boolean(false);
      // 文件条目：属性加句柄，句柄长度不是 4 的倍数，用来检验补齐处理
      w
        ..boolean(true)
        ..uint64(0x100000001)
        ..string('歌曲.flac')
        ..uint64(0xffffffff00000002)
        ..boolean(true);
      writeFattr3(w, type: nf3Reg, size: 3 << 31, fileId: 0x100000001);
      w
        ..boolean(true)
        ..opaque([0xde, 0xad, 0xbe, 0xef, 0x01]);
      // 目录条目：既无属性也无句柄
      w
        ..boolean(true)
        ..uint64(3)
        ..string('Albums')
        ..uint64(3)
        ..boolean(false)
        ..boolean(false);
      w
        ..boolean(false) // 条目列表结束
        ..boolean(true); // eof

      final page = parseReaddirplusReply(XdrReader(w.takeBytes()));
      expect(page.eof, isTrue);
      expect(page.cookieVerf, [1, 2, 3, 4, 5, 6, 7, 8]);
      expect(page.entries.map((e) => e.name), ['.', '歌曲.flac', 'Albums']);
      final song = page.entries[1];
      expect(song.fileId, 0x100000001);
      expect(song.cookie, 0xffffffff00000002);
      expect(song.attr!.size, 3 << 31);
      expect(song.attr!.isDir, isFalse);
      expect(song.handle, [0xde, 0xad, 0xbe, 0xef, 0x01]);
      expect(page.entries[0].attr!.isDir, isTrue);
      expect(page.entries[0].handle, isNull);
      expect(page.entries[2].attr, isNull);
      expect(page.entries[2].handle, isNull);
    });

    test('解析 READDIR 应答与错误状态', () {
      final w = XdrWriter()
        ..uint32(0)
        ..boolean(false)
        ..fixedOpaque(Uint8List(8))
        ..boolean(true)
        ..uint64(10)
        ..string('a.mp3')
        ..uint64(77)
        ..boolean(false)
        ..boolean(false);
      final page = parseReaddirReply(XdrReader(w.takeBytes()));
      expect(page.eof, isFalse);
      expect(page.entries.single.name, 'a.mp3');
      expect(page.entries.single.cookie, 77);

      final err = (XdrWriter()
            ..uint32(10004)
            ..boolean(false))
          .takeBytes();
      expect(() => parseReaddirplusReply(XdrReader(err)), throwsA(isA<NfsStatusException>().having((e) => e.status, 'status', nfs3ErrNotSupp)));
    });

    test('错误文案', () {
      expect(NfsStatusException.nfs(2).message, 'NFS3ERR_NOENT');
      expect(NfsStatusException.nfs(13).message, contains('insecure'));
      expect(NfsStatusException.nfs(1).message, contains('uid/gid'));
      expect(NfsStatusException.mount(13).message, contains('insecure'));
      expect(NfsStatusException.mount(2).message, startsWith('MNT3ERR_NOENT'));
      expect(NfsStatusException.nfs(12345).message, 'NFS3ERR 12345');
    });
  });
}
