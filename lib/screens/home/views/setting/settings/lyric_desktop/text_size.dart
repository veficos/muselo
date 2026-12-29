import '../../../../../../core/desktop_lyric.dart' show setDesktopLyricTextSize;
import 'desktop_lyric_slider.dart';

class TextSize extends DesktopLyricSlider {
  const TextSize({super.key})
      : super(settingKey: 'desktopLyric.style.fontSize', titleKey: 'setting_lyric_desktop_text_size', min: 100, max: 500, step: 2, apply: setDesktopLyricTextSize);
}
