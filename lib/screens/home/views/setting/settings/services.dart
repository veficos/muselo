import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../config/constant.dart';
import '../../../../../../core/cloud/accounts.dart';
import '../../../../../../core/cloud/drive.dart' show CloudProviderInfo;
import '../../../../../../core/cloud/models.dart';
import '../../../../../../core/cloud/providers.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../navigation/navigation.dart' as navigations;
import '../../../../../../screens/cloud_drive/actions.dart' show cloudProviderName;
import '../../../../../../screens/cloud_drive/provider_icon.dart';
import '../../../../../../store/common/state.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../utils/pixel_ratio.dart';

/// 网络存储协议的图标。
IconData networkProviderIcon(String providerId) => switch (providerId) {
  'smb' => CupertinoIcons.desktopcomputer,
  'nfs' => CupertinoIcons.square_stack_3d_up_fill,
  'ftp' => CupertinoIcons.arrow_up_arrow_down_square_fill,
  'webdav' => CupertinoIcons.globe,
  _ => CupertinoIcons.folder_fill,
};

/// 媒体服务器的图标。
IconData mediaServerIcon(String providerId) => switch (providerId) {
  'plex' => CupertinoIcons.play_rectangle_fill,
  'emby' => CupertinoIcons.tv_fill,
  _ => CupertinoIcons.film_fill,
};

String? get _homeId => commonState.componentIds[ComponentIds.home];

/// 设置 › 已连接的服务：网络云盘、网络存储、媒体服务器三类，版式一致——
/// 每类一组：已连接的账号（点按进入浏览），末行「添加…」。
/// 网盘种类多且部分需要配置，进入添加页；网络存储与媒体服务器种类少，直接弹下拉菜单选类型。
class Services extends StatefulWidget {
  const Services({super.key});
  @override
  State<Services> createState() => _ServicesState();
}

class _ServicesState extends State<Services> {
  @override
  void initState() {
    super.initState();
    initCloudAccounts();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<CloudAccount>>(
      valueListenable: cloudAccounts,
      builder: (context, all, _) {
        final networkIds = {for (final p in networkProviders) p.id};
        final mediaIds = {for (final p in mediaServerProviders) p.id};
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          _ServiceSection(
            titleKey: 'setting_services_cloud',
            addKey: 'setting_services_add_cloud',
            accounts: [for (final a in all) if (!networkIds.contains(a.provider) && !mediaIds.contains(a.provider)) a],
            icon: (_) => CupertinoIcons.cloud_fill,
            onAdd: (_) => navigations.pushCloudAddScreen(_homeId),
          ),
          _ServiceSection(
            titleKey: 'setting_network',
            addKey: 'setting_services_add_network',
            accounts: [for (final a in all) if (networkIds.contains(a.provider)) a],
            icon: networkProviderIcon,
            onAdd: (ctx) => _pickProvider(ctx, networkProviders, networkProviderIcon),
          ),
          _ServiceSection(
            titleKey: 'setting_media',
            addKey: 'setting_services_add_media',
            accounts: [for (final a in all) if (mediaIds.contains(a.provider)) a],
            icon: mediaServerIcon,
            onAdd: (ctx) => _pickProvider(ctx, mediaServerProviders, mediaServerIcon),
          ),
        ]);
      },
    );
  }
}

// 弹出下拉菜单选择服务类型，选中后进入该类型的登录页。
Future<void> _pickProvider(BuildContext context, List<CloudProviderInfo> providers, IconData Function(String) icon) async {
  final id = await showIosPullDownMenu<String>(
    context: context,
    anchor: iosMenuAnchorOf(context),
    sections: [
      IosMenuSection([for (final p in providers) IosMenuItem(p.id, cloudProviderName(p.id), icon: icon(p.id))]),
    ],
  );
  if (id != null) navigations.pushCloudLoginScreen(_homeId, id);
}

// 一类服务的分组：已连接账号（登录过期时在副标题注明），末行「添加…」。
class _ServiceSection extends StatelessWidget {
  final String titleKey;
  final String addKey;
  final List<CloudAccount> accounts;
  final IconData Function(String providerId) icon;
  final void Function(BuildContext rowContext) onAdd;
  const _ServiceSection({required this.titleKey, required this.addKey, required this.accounts, required this.icon, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return IosSection(
      header: context.t(titleKey),
      children: [
        for (final a in accounts)
          IosRow(
            key: ValueKey(a.id),
            title: a.name,
            subtitle: a.expired ? '${cloudProviderName(a.provider)} · ${context.t('cloud_login_expired')}' : cloudProviderName(a.provider),
            leading: CloudProviderIcon(a.provider, fallback: icon(a.provider)),
            chevron: true,
            onTap: () => navigations.pushCloudBrowserScreen(_homeId, a.id),
          ),
        Builder(
          builder: (rowContext) => IosRow(
            title: context.t(addKey),
            tinted: true,
            leading: SizedBox(
              width: scaleSizeW(29),
              child: Icon(CupertinoIcons.plus_circle_fill, size: scaleSizeW(22), color: IosColors.tint(theme)),
            ),
            onTap: () => onAdd(rowContext),
          ),
        ),
      ],
    );
  }
}
