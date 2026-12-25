import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/drive.dart';
import 'package:muselo/core/cloud/http.dart';
import 'package:muselo/core/cloud/library.dart';
import 'package:muselo/core/cloud/models.dart';
import 'package:muselo/core/cloud/providers.dart';
import 'package:muselo/core/cloud/providers/aliyun_web.dart';
import 'package:muselo/core/cloud/providers/cloud139.dart';
import 'package:muselo/core/cloud/providers/pikpak.dart';

// 网盘模块的纯逻辑测试：工具函数、签名算法、歌曲映射与网盘注册表，不发真实网络请求。

void main() {
  test('Cookie 合并：覆盖、新增与删除', () {
    final merged = mergeCookieHeader('a=1; b=2', [Cookie('b', '3'), Cookie('c', '4'), Cookie('a', '')]);
    expect(parseCookieHeader(merged), {'b': '3', 'c': '4'});
  });

  test('时间解析：秒、毫秒、ISO 与「日期 时间」', () {
    expect(parseTime(1700000000)!.millisecondsSinceEpoch, 1700000000000);
    expect(parseTime(1700000000123)!.millisecondsSinceEpoch, 1700000000123);
    expect(parseTime('2024-01-02T03:04:05Z')!.toUtc().hour, 3);
    expect(parseTime('2024-01-02 03:04:05')!.minute, 4);
    expect(parseTime(''), isNull);
    expect(parseTime(0), isNull);
  });

  test('dig 与 str：大整数 id 保持为字符串', () {
    final m = jsonDecode('{"data":{"list":[{"fid":123456789012345678}]}}');
    expect(str(dig(m, ['data', 'list', 0, 'fid'])), '123456789012345678');
    expect(dig(m, ['data', 'missing', 0]), isNull);
  });

  test('移动云盘 Authorization 解析与签名', () {
    final token = base64.encode(utf8.encode('pc:13800000000:abc|1|x|1893456000000|y'));
    final (account, expires) = parseAuthorization('Basic $token');
    expect(account, '13800000000');
    expect(expires, 1893456000000);
    final sign = cloud139Sign('{"fileId":"1"}', '2024-01-01 00:00:00', 'abcdefgh12345678');
    expect(sign, matches(RegExp(r'^[0-9A-F]{32}$')));
    // 签名是确定性的：输入相同则相同，请求体一变就变。
    expect(cloud139Sign('{"fileId":"1"}', '2024-01-01 00:00:00', 'abcdefgh12345678'), sign);
    expect(cloud139Sign('{"fileId":"2"}', '2024-01-01 00:00:00', 'abcdefgh12345678'), isNot(sign));
  });

  test('网盘文件夹歌曲：过滤音频、匹配同名歌词、拆分歌名歌手', () {
    final account = CloudAccount(id: 'acc', provider: 'cloud139', name: 'A');
    final songs = cloudFolderSongs(account, const [
      CloudFile(id: '1', name: '晴天 - 周杰伦.mp3', isDir: false, size: 10),
      CloudFile(id: '2', name: '晴天 - 周杰伦.LRC', isDir: false),
      CloudFile(id: '3', name: 'cover.jpg', isDir: false),
      CloudFile(id: '4', name: 'Sub', isDir: true),
      CloudFile(id: '5', name: 'a.flac', isDir: false),
    ]);
    expect(songs.map((s) => s['name']), ['a', '晴天']);
    final m = songs[1];
    expect(m['singer'], '周杰伦');
    expect(m['source'], cloudSource);
    expect(cloudMetaOf(m), {'account': 'acc', 'file': '1', 'name': '晴天 - 周杰伦.mp3', 'size': 10, 'lrc': '2'});
    expect(cloudMetaOf(songs[0])!.containsKey('lrc'), isFalse);
    // 歌曲 id 只由文件决定，换个文件名也保持不变。
    expect(cloudFolderSongs(account, const [CloudFile(id: '1', name: 'x.mp3', isDir: false)]).first['id'], m['id']);
  });

  test('网盘列表：网页登录网盘在前，开放平台网盘缺参数时不可登录，id 唯一', () {
    final ids = cloudProviders.map((p) => p.id).toList();
    expect(ids, [
      'aliyunweb', 'quark', 'guangya', 'cloud139', 'cloud189', //
      'cloud115', 'cloud123', 'baidu', 'pikpak', 'google', 'onedrive', 'dropbox', 'box',
    ]);
    expect(ids.toSet().length, ids.length);
    expect(cloudProviders.take(5).every((p) => p.login is WebLogin && p.available), isTrue);
    // 测试构建不带 --dart-define 的密钥，开放平台网盘都应显示为不可登录。
    expect(cloudProviders.skip(5).every((p) => p.requiredConfig.isNotEmpty && !p.available), isTrue);
    for (final id in ['aliyunweb', 'cloud139', 'cloud115', 'cloud123', 'baidu', 'pikpak', 'google', 'onedrive', 'dropbox', 'box']) {
      expect(cloudProviderById(id)!.supportsBackup, isTrue, reason: id);
    }
    expect(cloudProviderById('google')!.login, isA<OAuthLogin>().having((l) => l.systemBrowser, 'systemBrowser', isTrue));
    expect(cloudProviderById('cloud115')!.login, isA<QrLogin>());
    expect(cloudProviderById('pikpak')!.login, isA<PasswordLogin>());
    // 阿里云盘开放平台版已移除且不再恢复，启动时会清掉这类旧账号。
    expect(cloudProviderById('aliyun'), isNull);
  });

  test('PikPak GCID：按块 SHA-1 拼接后再取 SHA-1', () {
    final bytes = List<int>.generate(300000, (i) => i % 251);
    expect(pikpakGcid(bytes), '2C88EE02CBC41DB43993E5EB6095A7E4EBD8427F');
    expect(pikpakGcid(const []), 'DA39A3EE5E6B4B0D3255BFEF95601890AFD80709');
  });

  test('阿里云盘网页版设备签名：secp256k1 公钥与低 S 确定性签名', () {
    // 期望值取自网页版所用 secp256k1 SDK 的公开测试向量（私钥为 32 个 0x01 字节）。
    final device = AliyunDevice.fromHex('01' * 32);
    expect(device.publicHex,
        '041b84c5567b126440995d3ed5aaba0565d71e1834604819ff9c17f5e9d5dd078f70beaf8f588b541507fed6a642c5ab42dfdf8120a7f639de5122d47a69a8e8d1');
    expect(device.sign('device-a', 'subject-a'),
        '0e7ee17e1f5779ba1e3a5d4c89a7a6e1cc273ac0d3a023c3acbc890ff5f5d12066209162bf67efa00df6c9dff65955465b4192bcfa956949d4124906dfb530d401');
    expect(device.sign('device-a', 'subject-b'), isNot(device.sign('device-a', 'subject-a')));
    final fresh = AliyunDevice.create();
    expect(AliyunDevice.fromHex(fresh.privateHex).publicHex, fresh.publicHex);
  });

  test('阿里云盘网页登录：起始地址带 state 随机串，只拦截官网回调', () async {
    final login = aliyunWebProvider.login as WebLogin;
    final start = Uri.parse(login.startUrlFor!('n0nce'));
    expect(start.host, 'auth.aliyundrive.com');
    expect(jsonDecode(start.queryParameters['state']!), {'origin': 'https://www.aliyundrive.com/', 'muselo': 'n0nce'});
    expect(login.intercept!(Uri.parse('https://www.aliyundrive.com/drive'), 'n0nce'), isNull);
    expect(login.intercept!(Uri.parse('https://evil.test/sign/callback?code=x'), 'n0nce'), isNull);
    final state = Uri.encodeQueryComponent(jsonEncode({'origin': 'https://www.aliyundrive.com/', 'muselo': 'other'}));
    final mismatch = login.intercept!(Uri.parse('https://www.alipan.com/sign/callback?code=x&state=$state'), 'n0nce');
    expect(mismatch, isNotNull);
    await expectLater(mismatch, throwsA(isA<CloudException>()));
  });
}
