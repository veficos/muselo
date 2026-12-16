import '../../../../../../core/common.dart';
import '../../../../../../core/desktop_lyric.dart' show setDesktopLyricSingleLine;
import '../../components/setting_switch.dart';

class IsSingleLine extends SettingSwitch {
  const IsSingleLine({super.key}) : super('desktopLyric.isSingleLine', 'setting_lyric_desktop_single_line', onChange: _update);

  static void _update(bool value) {
    setDesktopLyricSingleLine(value).then((_) {
      updateSetting({'desktopLyric.isSingleLine': value});
    });
  }
}
