import 'package:flutter/material.dart';

import '../../components/glass/glass.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/common/text.dart';
import '../../config/global_data.dart';
import '../../core/version.dart';
import '../../lang/i18n.dart';
import '../../store/version/hook.dart';
import '../../store/version/state.dart';
import '../../theme/theme.dart';
import '../../utils/index.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/platform_features.dart';
import '../../utils/tools.dart' show openUrl;
import '../../utils/version.dart';
import 'modal_content.dart';
import '../../theme/tokens/tokens.dart';

const _currentVer = appVersionName;

/// 弹窗正文：当前版本、新版本、更新说明，以及当前版本之后的历史更新记录。
class _Content extends StatelessWidget {
  final String title;
  final VersionInfo? newVersionInfo;
  const _Content({required this.title, required this.newVersionInfo});

  @override
  Widget build(BuildContext context) {
    final history = <Map>[];
    final h = newVersionInfo?['history'];
    if (h is List) {
      for (final ver in h) {
        if (ver is Map && compareVer(_currentVer, ver['version'].toString()) < 0) history.add(ver);
      }
    }
    Widget label(String text) => Padding(padding: EdgeInsets.only(bottom: scaleSizeH(2)), child: MuseloText(text, size: MuseloType.ptText));
    Widget desc(String text) => MuseloText(text, size: MuseloType.ptLabel, lineHeight: 18, selectable: true);
    final descText = newVersionInfo?['desc']?.toString() ?? '';
    return Flexible(
      child: Padding(
        padding: EdgeInsetsDirectional.only(top: scaleSizeH(15), start: scaleSizeW(15), end: scaleSizeW(15), bottom: MuseloSpace.xl),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: EdgeInsets.only(bottom: scaleSizeH(15)), child: MuseloText(title, size: MuseloType.ptHeading, textAlign: TextAlign.center)),
          Flexible(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                label('${context.t('version_label_latest_ver')}${newVersionInfo?['version'] ?? ''}'),
                label('${context.t('version_label_current_ver')}$_currentVer'),
                if (descText.isNotEmpty) ...[
                  label(context.t('version_label_change_log')),
                  Padding(padding: EdgeInsetsDirectional.only(start: 10, top: 5), child: desc(descText)),
                ],
                if (history.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: scaleSizeH(15)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      label(context.t('version_label_history')),
                      Padding(
                        padding: EdgeInsetsDirectional.only(start: 10, top: 5),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (final item in history)
                            Padding(
                              padding: EdgeInsets.only(bottom: scaleSizeH(10)),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [label('v${item['version']}'), desc(item['desc']?.toString() ?? '')]),
                            ),
                        ]),
                      ),
                    ]),
                  ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// 版本更新弹窗：按检查 / 下载状态切换标题、提示与按钮。不支持应用内更新的平台改为引导打开发布页。
class VersionModal extends StatelessWidget {
  final String componentId;
  const VersionModal({super.key, required this.componentId});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return VersionInfoBuilder(
      builder: (context, versionInfo) => VersionDownloadProgressBuilder(
        builder: (context, progress) => VersionIgnoreBuilder(builder: (context, ignoreVersion) {
          String title;
          var tip = '';
          var ignoreShow = true;
          var confirmText = '';
          var confirmShow = true;
          var confirmDisabled = false;
          var closeText = context.t('version_btn_close');
          if (versionInfo.isLatest) {
            title = context.t('version_title_latest');
            ignoreShow = false;
            confirmText = context.t('version_btn_new');
            confirmShow = false;
            confirmDisabled = true;
          } else if (versionInfo.isUnknown) {
            title = context.t('version_title_unknown');
            tip = context.t('version_tip_unknown');
            ignoreShow = false;
            confirmText = context.t('version_btn_failed');
          } else {
            switch (versionInfo.status) {
              case 'downloading':
                title = context.t('version_title_new');
                tip = context.t('version_btn_downloading', {
                  'total': sizeFormate(progress.total),
                  'current': sizeFormate(progress.current),
                  'progress': progress.total > 0 ? (progress.current / progress.total * 100).toStringAsFixed(2) : '0',
                });
                ignoreShow = false;
                confirmText = context.t('version_btn_update');
                confirmDisabled = true;
                closeText = context.t('version_btn_min');
                break;
              case 'downloaded':
                title = context.t('version_title_update');
                ignoreShow = false;
                confirmText = context.t('version_btn_update');
                break;
              case 'checking':
                title = context.t('version_title_checking');
                ignoreShow = false;
                confirmText = context.t('version_btn_new');
                confirmShow = false;
                confirmDisabled = true;
                break;
              case 'error':
                title = context.t('version_title_failed');
                tip = context.t('version_tip_failed');
                confirmText = context.t('version_btn_failed');
                break;
              default:
                title = context.t('version_title_new');
                confirmText = context.t('version_btn_new');
                break;
            }
          }
          if (!supportsInAppUpdate && !versionInfo.isLatest && !versionInfo.isUnknown && versionInfo.status != 'checking') {
            title = context.t('version_title_new');
            tip = context.t('version_tip_ios_update');
            confirmText = context.t('version_btn_open_release');
          }
          final newVer = versionInfo.newVersion?['version']?.toString();
          final ignoreText = context.t(ignoreVersion == newVer ? 'version_btn_ignore_cancel' : 'version_btn_ignore');

          void handleConfirm() {
            if (!supportsInAppUpdate && !versionInfo.isLatest && !versionInfo.isUnknown) {
              openUrl(releasePageUrl());
            } else if (versionInfo.isLatest || versionInfo.isUnknown) {
              checkUpdate();
            } else if (versionInfo.status == 'downloaded') {
              updateApp();
            } else if (versionInfo.status == 'idle' || versionInfo.status == 'error') {
              downloadUpdate();
            }
          }

          // iOS 提醒框的按钮组：等宽胶囊按钮，主要操作放在最右侧并高亮。
          Widget btn(String text, VoidCallback onPress, {bool disabled = false, bool primary = false}) => Expanded(
                child: GlassPillButton(
                  text,
                  primary: primary,
                  expand: true,
                  disabled: disabled,
                  height: MuseloSize.ptCompactButton + 6,
                  padding: EdgeInsets.symmetric(horizontal: MuseloSpace.xs),
                  onPress: onPress,
                ),
              );
          final gap = SizedBox(width: MuseloSpace.sm);

          return ModalContent(children: [
            _Content(title: title, newVersionInfo: versionInfo.newVersion),
            if (tip.isNotEmpty)
              Padding(
                padding: EdgeInsetsDirectional.only(start: scaleSizeW(15), end: scaleSizeW(15), bottom: scaleSizeH(10)),
                child: MuseloText(tip, color: theme.tokens.accent),
              ),
            Padding(
              padding: EdgeInsetsDirectional.only(bottom: IosMetrics.rowInset, start: IosMetrics.rowInset, end: IosMetrics.rowInset),
              child: Row(children: [
                if (ignoreShow) ...[btn(ignoreText, () => setIgnoreVersion(ignoreVersion != newVer ? newVer : null)), gap],
                btn(closeText, () => hideModal(componentId), primary: !confirmShow),
                if (confirmShow) ...[gap, btn(confirmText, handleConfirm, disabled: confirmDisabled, primary: true)],
              ]),
            ),
          ]);
        }),
      ),
    );
  }
}
