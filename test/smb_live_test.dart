// 连接真实 SMB 服务器的端到端测试，未设置 MUSELO_SMB_TEST 时跳过。
//
//   MUSELO_SMB_TEST=host:port:share:user:password   需要认证的共享
//   MUSELO_SMB_GUEST=share                           可选，同一服务器上允许 guest 访问的共享
//
// 共享根目录需包含：
//   big.bin   3 MiB + 12345 字节，第 i 字节为 ((i * 7) + (i >> 11)) & 0xff
//   sub/      至少含一个文件的子目录
// big.bin 可这样生成：
//   python3 -I -c "n=3*1024*1024+12345; open('big.bin','wb').write(bytes(((i*7)+(i>>11))&0xff for i in range(n)))"
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/models.dart';
import 'package:muselo/core/cloud/network/smb.dart';

const bigSize = 3 * 1024 * 1024 + 12345;
int bigByte(int i) => ((i * 7) + (i >> 11)) & 0xff;

void main() {
  final spec = Platform.environment['MUSELO_SMB_TEST'];
  final guestShare = Platform.environment['MUSELO_SMB_GUEST'];
  final skip = spec == null || spec.isEmpty ? 'MUSELO_SMB_TEST not set' : null;
  final parts = (spec ?? '::::').split(':');
  final host = parts[0], port = int.tryParse(parts[1]) ?? 445, share = parts[2], user = parts[3], password = parts.sublist(4).join(':');

  Future<SmbClient> open() => SmbClient.connect(host: host, port: port, share: share, username: user, password: password);

  Future<List<int>> collect(Stream<List<int>> s) async => [for (final c in await s.toList()) ...c];

  void expectBig(List<int> got, int start) {
    for (var i = 0; i < got.length; i++) {
      if (got[i] != bigByte(start + i)) fail('byte mismatch at ${start + i}');
    }
  }

  test('列目录、大小与区间读取', () async {
    final c = await open();
    addTearDown(c.close);
    // ignore: avoid_print
    print('dialect 0x${c.dialect.toRadixString(16)}, signing ${c.signing}');
    final root = await c.list('');
    expect(root.any((e) => e.name == 'big.bin' && !e.isDir && e.size == bigSize), isTrue);
    expect(root.any((e) => e.name == 'sub' && e.isDir), isTrue);
    expect(root.any((e) => e.name == '.' || e.name == '..'), isFalse);
    final sub = await c.list('sub');
    expect(sub, isNotEmpty);
    final f = sub.firstWhere((e) => !e.isDir);
    expect(await c.size('sub/${f.name}'), f.size);
    expect(await c.size('big.bin'), bigSize);

    final all = await collect(c.read('big.bin', 0, bigSize));
    expect(all.length, bigSize);
    expectBig(all, 0);

    const s = 1234567, e = 2345679;
    final mid = await collect(c.read('big.bin', s, e));
    expect(mid.length, e - s);
    expectBig(mid, s);

    final tail = await collect(c.read('big.bin', bigSize - 10, bigSize + 1000));
    expect(tail.length, 10);
    expectBig(tail, bigSize - 10);

    await expectLater(c.size('missing.bin'), throwsA(isA<CloudException>()));
    await expectLater(c.size('sub'), throwsA(isA<CloudException>()));
    await expectLater(c.list('missing'), throwsA(isA<CloudException>()));
  }, skip: skip);

  test('取消读取后连接仍可用', () async {
    final c = await open();
    addTearDown(c.close);
    var got = 0;
    final done = Completer<void>();
    late StreamSubscription<List<int>> sub;
    sub = c.read('big.bin', 0, bigSize).listen((chunk) {
      got += chunk.length;
      if (!done.isCompleted) {
        done.complete();
        sub.cancel();
      }
    });
    await done.future;
    await sub.cancel();
    expect(got, lessThan(bigSize));
    expect(await c.size('big.bin'), bigSize);
    final again = await collect(c.read('big.bin', 100, 200));
    expectBig(again, 100);
  }, skip: skip);

  test('错误密码抛 CloudAuthExpired', () async {
    await expectLater(
      SmbClient.connect(host: host, port: port, share: share, username: user, password: '${password}x'),
      throwsA(isA<CloudAuthExpired>()),
    );
  }, skip: skip);

  test('不存在的共享抛 CloudException', () async {
    await expectLater(
      SmbClient.connect(host: host, port: port, share: 'no_such_share_x', username: user, password: password),
      throwsA(isA<CloudException>()),
    );
  }, skip: skip);

  test('guest 访问', () async {
    final c = await SmbClient.connect(host: host, port: port, share: guestShare!);
    addTearDown(c.close);
    final root = await c.list('');
    expect(root.any((e) => e.name == 'big.bin'), isTrue);
    expectBig(await collect(c.read('big.bin', 70000, 80000)), 70000);
  }, skip: skip ?? (guestShare == null || guestShare.isEmpty ? 'MUSELO_SMB_GUEST not set' : null));
}
