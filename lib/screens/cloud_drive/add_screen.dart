import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/ios/ios_list.dart';
import '../../core/cloud/accounts.dart';
import '../../core/cloud/drive.dart' show CloudProviderInfo;
import '../../core/cloud/providers.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../utils/tools.dart';
import 'actions.dart';
import 'provider_icon.dart';

/// 「添加网盘」页：选择网盘类型后进入登录页，登录成功（账号数增加）即自动返回。
///
/// 本次构建没有提供开发者应用参数的开放平台网盘标为「未内置」，点按只弹出说明。
class CloudAdd extends StatelessWidget {
  final String componentId;
  const CloudAdd({super.key, required this.componentId});

  Future<void> _open(CloudProviderInfo p) async {
    if (!p.available) {
      await tipDialog(message: i18n.t('cloud_not_available_tip', {'name': cloudProviderName(p.id)}));
      return;
    }
    await initCloudAccounts();
    final before = cloudAccounts.value.length;
    await navigations.pushCloudLoginScreen(componentId, p.id);
    if (cloudAccounts.value.length > before) navigations.pop(componentId);
  }

  @override
  Widget build(BuildContext context) {
    return CloudPage(
      componentId: componentId,
      title: i18n.t('cloud_add'),
      children: [
        IosSection(
          footer: i18n.t('cloud_add_free_tip'),
          children: [
            IosRowDivided(children: [
              for (final p in cloudProviders)
                IosRow(
                  title: cloudProviderName(p.id),
                  value: p.available ? null : i18n.t('cloud_not_available'),
                  leading: CloudProviderIcon(p.id, fallback: CupertinoIcons.cloud),
                  chevron: p.available,
                  onTap: () => _open(p),
                ),
            ]),
          ],
        ),
      ],
    );
  }
}
