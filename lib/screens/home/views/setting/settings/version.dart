import 'package:flutter/widgets.dart';

import '../../../../../config/global_data.dart';
import '../../../../../core/common.dart' show updateSetting;
import '../../../../../core/version.dart' show checkUpdate, showModal;
import '../../../../../lang/i18n.dart';
import '../../../../../store/setting/hook.dart';
import '../../../../../store/version/hook.dart';
import '../../../../../store/version/state.dart';
import '../../../../../utils/common.dart' show sizeFormate;
import '../../../../../utils/platform_features.dart';
import '../../../../../utils/version.dart' show isUpdateConfigured;
import '../components/button.dart' as setting;
import '../../../../../components/ios/ios_list.dart';
import 'other/_rows.dart';
import '../components/sub_title.dart';

const _currentVer = appVersionName;

/// 设置 › 版本：当前 / 最新版本、检查与下载状态、更新窗口入口、自动检查开关。
/// 没有配置更新源的构建只显示当前版本。
class Version extends StatelessWidget {
  const Version({super.key});

  void _handleOpenVersionModal() {
    showModal();
  }

  // 根据检查 / 下载状态给出分组标题与脚注；不支持应用内更新的平台（如 iOS）只提示去外部更新。
  (String, String) _getTitleTip(BuildContext context, VersionInfoState versionInfo, ProgressInfo progress) {
    if (versionInfo.status == 'unchecked') return (context.t('version_title_update'), '');
    if (versionInfo.status == 'checking') return (context.t('version_title_checking'), '');
    if (versionInfo.isLatest) return (context.t('version_tip_latest'), '');
    if (versionInfo.isUnknown) return (context.t('version_title_unknown'), context.t('version_tip_unknown'));
    if (!supportsInAppUpdate && versionInfo.status != 'checking') return (context.t('version_title_new'), context.t('version_tip_ios_update'));
    switch (versionInfo.status) {
      case 'downloading':
        return (
          context.t('version_title_new'),
          context.t('version_btn_downloading', {
            'total': sizeFormate(progress.total),
            'current': sizeFormate(progress.current),
            'progress': progress.total != 0 ? (progress.current / progress.total * 100).toStringAsFixed(2) : '0',
          }),
        );
      case 'downloaded':
        return (context.t('version_title_update'), '');
      case 'checking':
        return (context.t('version_title_checking'), '');
      case 'error':
        return (context.t('version_title_failed'), context.t('version_tip_failed'));
      default:
        return (context.t('version_title_new'), '');
    }
  }

  /// 打开「自动检查更新」时立即检查一次；关闭只影响之后的启动。
  void _handleAutoCheckChange(bool enable) {
    updateSetting({'common.checkUpdate': enable});
    if (enable) checkUpdate();
  }

  /// 「自动检查更新」开关；说明放在分组脚注里（iOS「设置」的写法）。
  Widget _autoCheckSection(BuildContext context) {
    return SettingValueBuilder<bool>(
      settingKey: 'common.checkUpdate',
      builder: (context, enable) => IosSection(
        footer: context.t('setting_version_auto_check_desc'),
        children: [
          IosSwitchRow(
            title: context.t('setting_version_auto_check'),
            value: enable == true,
            onChanged: _handleAutoCheckChange,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!isUpdateConfigured) {
      return IosSection(children: [
        SettingInfoRow(title: context.t('version_label_current_ver'), value: _currentVer),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      VersionInfoBuilder(
        builder: (context, versionInfo) => VersionDownloadProgressBuilder(builder: (context, progress) {
          final (title, tip) = _getTitleTip(context, versionInfo, progress);
          final status = versionInfo.status;
          final busy = status == 'checking' || status == 'downloading';
          // 已查到新版本：无论是否被忽略，都可以再次打开更新窗口
          final hasNew = status != 'unchecked' && !versionInfo.isLatest && !versionInfo.isUnknown && versionInfo.newVersion != null;
          return SubTitle(
            title: title,
            footer: tip.isEmpty ? null : tip,
            children: [
              // 没检查过或获取失败（内部记作 0.0.0）时不显示「最新版本」
              if (status != 'unchecked' && !versionInfo.isUnknown && versionInfo.newVersion != null)
                SettingInfoRow(title: context.t('version_label_latest_ver'), value: '${versionInfo.newVersion?['version'] ?? ''}'),
              SettingInfoRow(title: context.t('version_label_current_ver'), value: _currentVer),
              if (hasNew) setting.Button(context.t('setting_version_show_ver_modal'), onPress: _handleOpenVersionModal),
              if (!busy && status != 'downloaded')
                setting.Button(context.t('setting_version_check_now'), onPress: () => checkUpdate(manual: true)),
            ],
          );
        }),
      ),
      _autoCheckSection(context),
    ]);
  }
}
