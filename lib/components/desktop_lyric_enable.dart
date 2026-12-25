import 'package:flutter/widgets.dart';

import '../core/common.dart';
import '../core/desktop_lyric.dart';
import '../lang/i18n.dart';
import '../utils/log.dart';
import 'ios/ios_alert.dart';

/// 桌面歌词开关（无界面，通过 [DesktopLyricEnableState.setEnabled] 调用）。没有悬浮窗权限时用居中的 iOS 警告框
/// 说明并请用户前往开启（原先是底部 sheet + 两个并排胶囊按钮，与应用里其它确认框不一致）。
class DesktopLyricEnable extends StatefulWidget {
  const DesktopLyricEnable({super.key});
  @override
  State<DesktopLyricEnable> createState() => DesktopLyricEnableState();
}

class DesktopLyricEnableState extends State<DesktopLyricEnable> {
  void setEnabled(bool enabled) => _handleChangeEnableDesktopLyric(enabled);

  Future<void> _handlePermissionPrompt() async {
    if (!mounted) return;
    final r = await showIosAlert(
      context: context,
      message: i18n.t('setting_lyric_desktop_permission_tip'),
      actions: [
        IosAlertAction(i18n.t('disagree'), cancel: true),
        IosAlertAction(i18n.t('agree_go'), preferred: true),
      ],
    );
    if (r == 1) {
      openDesktopLyricOverlayPermissionActivity();
    } else {
      // 不同意：开关就地回到关闭，不再额外提示。
      updateSetting({'desktopLyric.enable': false});
    }
  }

  Future<void> _handleChangeEnableDesktopLyric(bool isEnable) async {
    if (isEnable) {
      try {
        await checkDesktopLyricOverlayPermission();
        await showDesktopLyric();
      } catch (err) {
        // 权限检查或显示失败一律当作缺少悬浮窗权限处理。
        log.warn('enable desktop lyric failed: $err');
        _handlePermissionPrompt();
      }
    } else {
      await hideDesktopLyric();
    }
    updateSetting({'desktopLyric.enable': isEnable});
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
