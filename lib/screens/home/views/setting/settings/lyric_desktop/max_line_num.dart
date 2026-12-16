import '../../../../../../core/desktop_lyric.dart' show setDesktopLyricMaxLineNum;
import 'desktop_lyric_slider.dart';

class MaxLineNum extends DesktopLyricSlider {
  const MaxLineNum({super.key})
      : super(settingKey: 'desktopLyric.maxLineNum', titleKey: 'setting_lyric_desktop_maxlineNum', min: 1, max: 8, step: 1, apply: setDesktopLyricMaxLineNum);
}
