import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../utils/tools.dart';
import '../../components/setting_switch.dart';

/// 音频卸载（仅 Android）：说明在组页脚；切换后提示需要重启应用才生效。
class IsEnableAudioOffload extends SettingFooterSwitch {
  const IsEnableAudioOffload({super.key})
      : super('player.isEnableAudioOffload', 'setting_play_audio_offload', helpDescKey: 'setting_play_audio_offload_tip', onChange: _change);

  // 提示文案与音频焦点共用「重启后生效」的提示。
  static void _change(bool value) {
    updateSetting({'player.isEnableAudioOffload': value});
    toast(i18n.t('setting_play_handle_audio_focus_tip'));
  }
}

