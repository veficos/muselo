import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../utils/tools.dart';
import '../../components/setting_switch.dart';

/// 音频焦点处理（仅 Android）：切换后提示需要重启应用才生效。
class IsHandleAudioFocus extends SettingSwitch {
  const IsHandleAudioFocus({super.key}) : super('player.isHandleAudioFocus', 'setting_play_handle_audio_focus', onChange: _change);

  static void _change(bool value) {
    updateSetting({'player.isHandleAudioFocus': value});
    toast(i18n.t('setting_play_handle_audio_focus_tip'));
  }
}
