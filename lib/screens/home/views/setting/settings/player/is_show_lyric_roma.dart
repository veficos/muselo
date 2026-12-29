import '../../../../../../core/common.dart';
import '../../../../../../core/lyric.dart' show toggleRoma;
import '../../components/setting_switch.dart';

class IsShowLyricRoma extends SettingSwitch {
  const IsShowLyricRoma({super.key}) : super('player.isShowLyricRoma', 'setting_play_show_roma', onChange: _update);

  static void _update(bool value) {
    updateSetting({'player.isShowLyricRoma': value});
    toggleRoma(value);
  }
}
