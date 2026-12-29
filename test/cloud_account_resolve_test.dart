import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/accounts.dart';
import 'package:muselo/core/cloud/library.dart';
import 'package:muselo/core/cloud/models.dart';

// 网盘歌曲跨设备找回账号：歌曲记录的账号 id 在本机不存在时，按网盘类型、用户与文件 id 找到同一账号。

CloudAccount _aliyun(String id, String userId, String driveId) =>
    CloudAccount(id: id, provider: 'aliyunweb', name: 'a', userId: userId, auth: {'driveId': driveId, 'resourceDriveId': 'r$driveId'});

void main() {
  tearDown(() => cloudAccounts.value = const []);

  test('账号 id 由网盘类型与用户算出：同一账号在任何设备上相同', () {
    expect(cloudAccountIdFor('aliyunweb', '42'), cloudAccountIdFor('aliyunweb', '42'));
    expect(cloudAccountIdFor('aliyunweb', '42'), startsWith('aliyunweb_u'));
    expect(cloudAccountIdFor('aliyunweb', '42'), isNot(cloudAccountIdFor('aliyunweb', '43')));
    expect(cloudAccountIdFor('aliyunweb', '42'), isNot(cloudAccountIdFor('baidu', '42')));
  });

  test('同 id 直接命中；旧 id 在只有一个同类账号时找回', () {
    final a = _aliyun('aliyunweb_u000000000001', '42', '100');
    cloudAccounts.value = [a];
    expect(cloudAccountById('aliyunweb_u000000000001'), same(a));
    // 其他设备登录时的旧式 id（带登录时间）
    expect(cloudAccountById('aliyunweb_1797518599794'), same(a));
    expect(cloudAccountById('baidu_1797518599794'), isNull);
    expect(cloudAccountById('nounderscore'), isNull);
  });

  test('歌曲记录了用户时只认同一用户', () {
    final a = _aliyun('aliyunweb_1', '42', '100');
    cloudAccounts.value = [a];
    expect(cloudAccountById('aliyunweb_9', userId: '42'), same(a));
    expect(cloudAccountById('aliyunweb_9', userId: '43'), isNull);
  });

  test('同一网盘多个账号：阿里云盘按文件 id 中的盘 id 判断归属', () {
    final a = _aliyun('aliyunweb_1', '42', '100'), b = _aliyun('aliyunweb_2', '43', '200');
    cloudAccounts.value = [a, b];
    expect(cloudAccountById('aliyunweb_9', fileId: '200:abc'), same(b));
    expect(cloudAccountById('aliyunweb_9', fileId: 'r100:abc'), same(a));
    expect(cloudAccountById('aliyunweb_9', fileId: '300:abc'), isNull);
    expect(cloudAccountById('aliyunweb_9'), isNull);
  });

  test('新歌曲带上网盘用户，cloudAccountOfSong 据此找回', () {
    final old = _aliyun('aliyunweb_1797518599794', '42', '100');
    final song = cloudMusicInfo(old, const CloudFile(id: '100:f1', name: '歌 - 人.mp3', isDir: false, size: 1));
    final c = cloudMetaOf(song)!;
    expect(c['user'], '42');
    // 另一台设备：同一账号是新式 id，另有一个同网盘的其他账号
    final here = _aliyun(cloudAccountIdFor('aliyunweb', '42'), '42', '100');
    cloudAccounts.value = [_aliyun('aliyunweb_2', '43', '200'), here];
    expect(cloudAccountOfSong(c), same(here));
  });
}
