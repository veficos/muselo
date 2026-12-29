import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../../plugins/storage.dart';
import 'drive.dart';
import 'models.dart';
import 'providers.dart';

// 网盘账号的持久化与网盘实例缓存。账号列表保存在本机存储，变化通过 [cloudAccounts] 通知界面。
//
// 歌单里的网盘歌曲记录所属账号的 id。账号 id 由网盘类型与网盘侧用户 id 算出（见 [cloudAccountIdFor]），
// 同一网盘账号在任何设备上登录都是同一个 id，歌单备份到另一台设备后可以直接播放。
// 早期版本的账号 id 带登录时间、每台设备不同，[cloudAccountById] 会按网盘类型与用户找回对应的账号。

/// 已登录网盘账号的存储键。
const _accountsKey = '@cloud_accounts';

/// 旧版应用内「开发者应用」配置的存储键。现在网盘密钥只来自编译时参数，启动时清掉残留数据。
const _legacyConfigKey = '@cloud_client_config';

/// 当前已登录的网盘账号列表；每次修改都替换为新列表以触发通知。
final cloudAccounts = ValueNotifier<List<CloudAccount>>(const []);
Future<void>? _loading;
/// 账号 id → 网盘实例缓存；账号对象被替换或凭据更新后会重建。
final Map<String, CloudDrive> _drives = {};

/// 载入已保存的账号，只执行一次；其余账号操作都会先等待它完成。
Future<void> initCloudAccounts() => _loading ??= _load();

Future<void> _load() async {
  final raw = await getData<dynamic>(_accountsKey);
  if (raw is List) {
    final all = [for (final a in raw.map(CloudAccount.fromJson)) ?a];
    // 已不再支持的网盘（如阿里云盘开放平台版）的账号连同凭据一起删除。
    cloudAccounts.value = [for (final a in all) if (cloudProviderById(a.provider) != null) a];
    if (cloudAccounts.value.length != all.length) await _saveAccounts();
  }
  if (await getData<dynamic>(_legacyConfigKey) != null) await removeData(_legacyConfigKey);
}

/// 由网盘类型与网盘侧用户 id 算出的账号 id，形如 `aliyunweb_u1a2b3c4d5e6f`。
String cloudAccountIdFor(String provider, String userId) =>
    '${provider}_u${md5.convert(utf8.encode('$provider\n$userId')).toString().substring(0, 12)}';

/// 按 id 查找账号。找不到同 id 的账号时（歌曲来自其他设备，或账号删除后重新登录过），在同一网盘的账号中找回：
/// 给了 [userId]（歌曲记录的网盘用户）时只认同一用户；没有记录用户的旧歌曲，该网盘只登录了一个账号时就用它，
/// 登录了多个时用 [fileId] 判断文件属于哪个账号（网盘支持时）。
CloudAccount? cloudAccountById(String id, {String? userId, String? fileId}) {
  final accounts = cloudAccounts.value;
  for (final a in accounts) {
    if (a.id == id) return a;
  }
  final sep = id.indexOf('_');
  if (sep <= 0) return null;
  final provider = id.substring(0, sep);
  final same = [for (final a in accounts) if (a.provider == provider) a];
  if (same.isEmpty) return null;
  if (userId != null && userId.isNotEmpty) {
    for (final a in same) {
      if (a.userId == userId) return a;
    }
    return null;
  }
  if (same.length == 1) return same.single;
  final owns = cloudProviderById(provider)?.ownsFile;
  if (owns == null || fileId == null) return null;
  final owners = [for (final a in same) if (owns(a, fileId)) a];
  return owners.length == 1 ? owners.single : null;
}

/// 网盘歌曲（[cloudMetaOf] 的结果）所属的账号；本机没有登录该账号时返回 null。
CloudAccount? cloudAccountOfSong(Map<String, dynamic> cloud) =>
    cloudAccountById(cloud['account'] as String, userId: cloud['user'] as String?, fileId: cloud['file'] as String?);

Future<void> _saveAccounts() => saveData(_accountsKey, [for (final a in cloudAccounts.value) a.toJson()]);

/// 保存已存在账号的修改（如凭据刷新后）；账号不在列表中时忽略。
Future<void> saveCloudAccount(CloudAccount account) async {
  await initCloudAccounts();
  final list = [...cloudAccounts.value];
  final idx = list.indexWhere((a) => a.id == account.id);
  if (idx < 0) return;
  list[idx] = account;
  cloudAccounts.value = list;
  await _saveAccounts();
}

/// 登录成功后添加账号；同一网盘的同一用户已存在时只更新其凭据（并清除过期标记），返回最终的账号对象。
Future<CloudAccount> addCloudAccount(String provider, CloudLoginResult result) async {
  await initCloudAccounts();
  final list = [...cloudAccounts.value];
  final idx = result.userId.isEmpty ? -1 : list.indexWhere((a) => a.provider == provider && a.userId == result.userId);
  CloudAccount account;
  if (idx >= 0) {
    account = list[idx]
      ..auth = result.auth
      ..expired = false;
    if (result.name.isNotEmpty) account.name = result.name;
    list[idx] = account;
    _drives.remove(account.id);
  } else {
    account = CloudAccount(
      id: result.userId.isEmpty ? '${provider}_${DateTime.now().millisecondsSinceEpoch}' : cloudAccountIdFor(provider, result.userId),
      provider: provider,
      name: result.name.isEmpty ? provider : result.name,
      userId: result.userId,
      auth: result.auth,
    );
    list.add(account);
  }
  cloudAccounts.value = list;
  await _saveAccounts();
  return account;
}

/// 删除账号及其网盘实例缓存。
Future<void> removeCloudAccount(String id) async {
  await initCloudAccounts();
  cloudAccounts.value = [for (final a in cloudAccounts.value) if (a.id != id) a];
  _drives.remove(id);
  await _saveAccounts();
}

Future<void> renameCloudAccount(String id, String name) async {
  final a = cloudAccountById(id);
  if (a == null) return;
  a.name = name;
  await saveCloudAccount(a);
}

/// 取账号对应的网盘操作对象（带缓存）；网盘类型未知时返回 null。
CloudDrive? cloudDriveFor(CloudAccount account) {
  final cached = _drives[account.id];
  if (cached != null && identical(cached.account, account)) return cached;
  final provider = cloudProviderById(account.provider);
  if (provider == null) return null;
  return _drives[account.id] = provider.create(account);
}
