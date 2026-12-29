import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/models.dart';
import 'package:muselo/core/cloud/network/nfs.dart';

// 连接真实 NFS 服务器的端到端测试，未设置 MUSELO_NFS_TEST 时跳过。
//
// MUSELO_NFS_TEST 格式为 `host:port:mountPort:exportPath`；mountPort 可留空，此时先查端口映射器，再回退到 NFS 端口。
// 导出目录需包含：
// - `big.bin`：大于 2 MiB，第 i 字节为 `(i * 7 + i ~/ 251) % 256`；
// - `a.mp3`、`sub/hello.txt`（内容为 `hello\n`）、`sub/deeper/`。
// 可选用 MUSELO_NFS_UID / MUSELO_NFS_GID 指定 AUTH_SYS 身份，默认 65534（nobody）。
void main() {
  final spec = Platform.environment['MUSELO_NFS_TEST'];
  final skip = spec == null || spec.isEmpty ? 'set MUSELO_NFS_TEST=host:port:mountPort:exportPath' : null;

  late String host;
  late int port;
  int? mountPort;
  late String export;
  if (skip == null) {
    final parts = spec!.split(':');
    host = parts[0];
    port = int.parse(parts[1]);
    mountPort = parts[2].isEmpty ? null : int.parse(parts[2]);
    export = parts.sublist(3).join(':');
  }

  int expectedByte(int i) => (i * 7 + i ~/ 251) % 256;

  Future<NfsClient> open() => NfsClient.connect(
        host: host,
        port: port,
        mountPort: mountPort,
        exportPath: export,
        uid: int.tryParse(Platform.environment['MUSELO_NFS_UID'] ?? '') ?? 65534,
        gid: int.tryParse(Platform.environment['MUSELO_NFS_GID'] ?? '') ?? 65534,
        timeout: const Duration(seconds: 10),
      );

  Future<Uint8List> collect(Stream<List<int>> s) async {
    final b = BytesBuilder(copy: false);
    await for (final c in s) {
      b.add(c);
    }
    return b.takeBytes();
  }

  void expectPattern(Uint8List data, int start) {
    for (var i = 0; i < data.length; i++) {
      if (data[i] != expectedByte(start + i)) fail('byte mismatch at ${start + i}');
    }
  }

  group('NFS live', () {
    test('列目录、大小与区间读取', () async {
      final c = await open();
      addTearDown(c.close);
      // ignore: avoid_print
      print('mounted via ${c.mountVia} (mount port ${c.mountPort}), read chunk ${c.readChunk}');

      final root = await c.list('');
      final byName = {for (final e in root) e.name: e};
      expect(byName.keys, containsAll(['big.bin', 'a.mp3', 'sub']));
      expect(byName['sub']!.isDir, isTrue);
      expect(byName['big.bin']!.isDir, isFalse);
      expect(byName['big.bin']!.size, greaterThan(2 << 20));

      final sub = await c.list('sub');
      expect(sub.map((e) => e.name), containsAll(['hello.txt', 'deeper']));
      expect(sub.firstWhere((e) => e.name == 'deeper').isDir, isTrue);
      expect(sub.firstWhere((e) => e.name == 'hello.txt').size, 6);
      expect(await collect(c.read('sub/hello.txt', 0, 100)), 'hello\n'.codeUnits);

      final size = await c.size('big.bin');
      expect(size, byName['big.bin']!.size);

      // 读取整个文件。
      final all = await collect(c.read('big.bin', 0, size));
      expect(all.length, size);
      expectPattern(all, 0);

      // 跨越多个读块边界的中间区间。
      final chunk = c.readChunk;
      final start = chunk - 1234;
      final end = min(start + chunk * 2 + 77, size);
      final mid = await collect(c.read('big.bin', start, end));
      expect(mid.length, end - start);
      expectPattern(mid, start);

      // 区间超出文件末尾时只返回到结尾为止；起点就越界时返回空。
      final tail = await collect(c.read('big.bin', size - 10, size + 1000));
      expect(tail.length, 10);
      expectPattern(tail, size - 10);
      expect(await collect(c.read('big.bin', size + 5, size + 10)), isEmpty);
    });

    test('读取中途取消', () async {
      final c = await open();
      addTearDown(c.close);
      final size = await c.size('big.bin');
      var received = 0;
      final done = Completer<void>();
      late StreamSubscription<List<int>> sub;
      sub = c.read('big.bin', 0, size).listen((chunk) {
        received += chunk.length;
        if (received >= c.readChunk) {
          sub.cancel().then((_) => done.complete());
        }
      }, onDone: () => done.complete());
      await done.future;
      expect(received, lessThan(size));
      // 取消读取后同一会话仍可继续使用。
      final again = await collect(c.read('big.bin', 100, 200));
      expectPattern(again, 100);
    });

    test('不存在的路径与目录', () async {
      final c = await open();
      addTearDown(c.close);
      await expectLater(c.size('no/such/file.mp3'), throwsA(isA<CloudException>().having((e) => e.message, 'message', contains('NOENT'))));
      await expectLater(c.list('missing-dir'), throwsA(isA<CloudException>()));
      await expectLater(c.size('sub'), throwsA(isA<CloudException>()));
      await expectLater(collect(c.read('nope.bin', 0, 10)), throwsA(isA<CloudException>()));
      await c.close();
      await c.close();
    });

    test('不存在的导出目录', () async {
      await expectLater(
        NfsClient.connect(host: host, port: port, mountPort: mountPort, exportPath: '/definitely/not/exported', timeout: const Duration(seconds: 10)),
        throwsA(isA<CloudException>()),
      );
    });
  }, skip: skip);
}
