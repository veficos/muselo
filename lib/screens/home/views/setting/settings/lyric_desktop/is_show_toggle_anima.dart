import '../../../../../../core/common.dart';
import '../../../../../../core/desktop_lyric.dart' show setShowDesktopLyricToggleAnima;
import '../../components/setting_switch.dart';

class IsShowToggleAnima extends SettingSwitch {
  const IsShowToggleAnima({super.key}) : super('desktopLyric.showToggleAnima', 'setting_lyric_desktop_toggle_anima', onChange: _update);

  static void _update(bool value) {
    setShowDesktopLyricToggleAnima(value).then((_) {
      updateSetting({'desktopLyric.showToggleAnima': value});
    });
  }
}
