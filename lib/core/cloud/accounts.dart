import 'package:flutter/foundation.dart';

import '../../plugins/storage.dart';
import 'drive.dart';
import 'models.dart';
import 'providers.dart';

/// 已登录的网盘账号，保存在本机存储。
const _accountsKey = '@cloud_accounts';

/// 旧版应用内「开发者应用」配置；现在只用编译时参数，启动时清掉残留。
const _legacyConfigKey = '@cloud_client_config';

final cloudAccounts = ValueNotifier<List<CloudAccount>>(const []);
Future<void>? _loading;
final Map<String, CloudDrive> _drives = {};

Future<void> initCloudAccounts() => _loading ??= _load();

Future<void> _load() async {
  final raw = await getData<dynamic>(_accountsKey);
  if (raw is List) {
    final all = [for (final a in raw.map(CloudAccount.fromJson)) ?a];
    // 已不再支持的网盘（如阿里云盘开放平台版）的账号连同凭据一起删除
    cloudAccounts.value = [for (final a in all) if (cloudProviderById(a.provider) != null) a];
    if (cloudAccounts.value.length != all.length) await _saveAccounts();
  }
  if (await getData<dynamic>(_legacyConfigKey) != null) await removeData(_legacyConfigKey);
}

CloudAccount? cloudAccountById(String id) {
  for (final a in cloudAccounts.value) {
    if (a.id == id) return a;
  }
  return null;
}

Future<void> _saveAccounts() => saveData(_accountsKey, [for (final a in cloudAccounts.value) a.toJson()]);

/// 保存账号（凭据刷新后调用）。
Future<void> saveCloudAccount(CloudAccount account) async {
  await initCloudAccounts();
  final list = [...cloudAccounts.value];
  final idx = list.indexWhere((a) => a.id == account.id);
  if (idx < 0) return;
  list[idx] = account;
  cloudAccounts.value = list;
  await _saveAccounts();
}

/// 登录成功后添加账号；同一网盘的同一用户已存在时更新其凭据。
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
      id: '${provider}_${DateTime.now().millisecondsSinceEpoch}',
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

/// 账号对应的网盘操作对象；网盘类型未知时返回 null。
CloudDrive? cloudDriveFor(CloudAccount account) {
  final cached = _drives[account.id];
  if (cached != null && identical(cached.account, account)) return cached;
  final provider = cloudProviderById(account.provider);
  if (provider == null) return null;
  return _drives[account.id] = provider.create(account);
}
