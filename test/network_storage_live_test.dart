// 网络存储端到端测试：登录表单 → 列目录 → 按区间读取 / 取下载地址。
// 需要本机测试服务器，未设置环境变量时跳过：
//   MUSELO_NET_FTP=host:port:user:pass     MUSELO_NET_WEBDAV=url|user|pass
//   MUSELO_NET_SMB=host:port/share:user:pass   MUSELO_NET_NFS=host:port/export
//   MUSELO_NET_ALIST=url|user|pass
// 服务器根目录需要有 big.bin：字节 i 的值为 (i*7 + i~/251) % 256（nfs_live_test 的数据），
// SMB 用 smb_live_test 的数据：((i*7) + (i>>11)) & 0xff。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/drive.dart';
import 'package:muselo/core/cloud/models.dart';
import 'package:muselo/core/cloud/providers.dart';

int _byte(int i) => (i * 7 + i ~/ 251) % 256;
int _smbByte(int i) => ((i * 7) + (i >> 11)) & 0xff;

Future<void> _check(String providerId, Map<String, String> form, {bool stream = true, int Function(int) byte = _byte}) async {
  final p = cloudProviderById(providerId)!;
  expect(p.network, isTrue);
  final login = p.login as ServerLogin;
  final result = await login.login(form);
  final account = CloudAccount(id: 'test-$providerId', provider: providerId, name: result.name, userId: result.userId, auth: result.auth);
  final drive = p.create(account);
  final root = await drive.listRaw(drive.rootId);
  final big = root.firstWhere((f) => f.name == 'big.bin');
  expect(big.isDir, isFalse);
  if (stream) {
    final s = await (drive as CloudStreamDrive).openRaw(big.id);
    expect(s.size, greaterThan(2 << 20));
    final start = 1000000, end = 1000000 + 300000;
    final bytes = <int>[];
    await for (final c in s.read(start, end)) {
      bytes.addAll(c);
    }
    await s.close();
    expect(bytes.length, end - start);
    for (var i = 0; i < bytes.length; i += 997) {
      expect(bytes[i], byte(start + i), reason: 'offset ${start + i}');
    }
  } else {
    final link = await drive.linkRaw(big.id);
    final client = HttpClient();
    final req = await client.getUrl(Uri.parse(link.url));
    link.headers.forEach((k, v) => req.headers.set(k, v));
    req.headers.set('Range', 'bytes=1000000-1000999');
    final res = await req.close();
    final bytes = await res.fold<List<int>>([], (a, b) => a..addAll(b));
    client.close();
    expect(res.statusCode, 206);
    expect(bytes.length, 1000);
    expect(bytes[0], byte(1000000));
  }
  // 错误密码
  if ((form['password'] ?? '').isNotEmpty) {
    expect(() => login.login({...form, 'password': 'wrong-password'}), throwsA(isA<CloudAuthExpired>()));
  }
}

void main() {
  final env = Platform.environment;
  test('ftp', () async {
    final v = env['MUSELO_NET_FTP']!.split(':');
    await _check('ftp', {'host': '${v[0]}:${v[1]}', 'username': v[2], 'password': v[3]});
  }, skip: env['MUSELO_NET_FTP'] == null);
  test('webdav', () async {
    final v = env['MUSELO_NET_WEBDAV']!.split('|');
    await _check('webdav', {'url': v[0], 'username': v[1], 'password': v[2]}, stream: false);
  }, skip: env['MUSELO_NET_WEBDAV'] == null);
  test('smb', () async {
    final v = env['MUSELO_NET_SMB']!.split(':');
    final share = v[1].substring(v[1].indexOf('/') + 1);
    await _check('smb', {'host': '${v[0]}:${v[1].split('/').first}', 'path': share, 'username': v[2], 'password': v[3]}, byte: _smbByte);
  }, skip: env['MUSELO_NET_SMB'] == null);
  test('nfs', () async {
    final v = env['MUSELO_NET_NFS']!;
    final slash = v.indexOf('/');
    await _check('nfs', {'host': v.substring(0, slash), 'path': v.substring(slash)});
  }, skip: env['MUSELO_NET_NFS'] == null);
  test('alist', () async {
    final v = env['MUSELO_NET_ALIST']!.split('|');
    await _check('alist', {'url': v[0], 'username': v[1], 'password': v[2]}, stream: false);
  }, skip: env['MUSELO_NET_ALIST'] == null);
}
