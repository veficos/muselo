import '../../../../../../core/common.dart';
import '../../../../../../core/desktop_lyric.dart' show setShowDesktopLyricToggleAnima;
import '../../components/setting_switch.dart';

class IsShowToggleAnima extends SettingSwitch {
  const IsShowToggleAnima({super.key}) : super('desktopLyric.showToggleAnima', 'setting_lyric_desktop_toggle_anima', onChange: _update);

  // 先通知原生歌词窗，成功后再写入设置。
  static void _update(bool value) {
    setShowDesktopLyricToggleAnima(value).then((_) {
      updateSetting({'desktopLyric.showToggleAnima': value});
    });
  }
}
