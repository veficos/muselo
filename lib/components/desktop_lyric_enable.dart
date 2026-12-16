import 'package:flutter/widgets.dart';

import '../core/common.dart';
import '../core/desktop_lyric.dart';
import '../lang/i18n.dart';
import '../utils/tools.dart';
import 'common/confirm_alert.dart';
import '../utils/frame.dart';

class DesktopLyricEnable extends StatefulWidget {
  const DesktopLyricEnable({super.key});
  @override
  State<DesktopLyricEnable> createState() => DesktopLyricEnableState();
}

class DesktopLyricEnableState extends State<DesktopLyricEnable> {
  bool _visible = false;
  final _alertKey = GlobalKey<MuseloConfirmAlertState>();

  void setEnabled(bool enabled) => _handleChangeEnableDesktopLyric(enabled);

  void _handleShowModal() {
    if (!mounted) return;
    if (_visible) {
      _alertKey.currentState?.setVisible(true);
    } else {
      setState(() => _visible = true);
      requestAnimationFrame(() {
        final alert = _alertKey.currentState;
        if (alert != null) {
          alert.setVisible(true);
          return;
        }
        requestLayoutFrame(() => _alertKey.currentState?.setVisible(true));
      });
    }
  }

  Future<void> _handleChangeEnableDesktopLyric(bool isEnable) async {
    if (isEnable) {
      try {
        await checkDesktopLyricOverlayPermission();
        await showDesktopLyric();
      } catch (err) {
        // ignore: avoid_print
        print(err);
        _handleShowModal();
      }
    } else {
      await hideDesktopLyric();
    }
    updateSetting({'desktopLyric.enable': isEnable});
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return MuseloConfirmAlert(
      key: _alertKey,
      onCancel: () {
        updateSetting({'desktopLyric.enable': false});
        toast(i18n.t('disagree_tip'), 'long');
      },
      onConfirm: () {
        _alertKey.currentState?.setVisible(false);
        openDesktopLyricOverlayPermissionActivity();
      },
      bgHide: false,
      closeBtn: false,
      cancelText: context.t('disagree'),
      confirmText: context.t('agree_go'),
      text: context.t('setting_lyric_desktop_permission_tip'),
    );
  }
}
