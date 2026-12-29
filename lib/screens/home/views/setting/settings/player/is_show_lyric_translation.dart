import '../../../../../../core/common.dart';
import '../../../../../../core/lyric.dart' show toggleTranslation;
import '../../components/setting_switch.dart';

class IsShowLyricTranslation extends SettingSwitch {
  const IsShowLyricTranslation({super.key}) : super('player.isShowLyricTranslation', 'setting_play_show_translation', onChange: _update);

  static void _update(bool value) {
    updateSetting({'player.isShowLyricTranslation': value});
    toggleTranslation(value);
  }
}
