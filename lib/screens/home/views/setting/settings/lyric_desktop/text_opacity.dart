import '../../../../../../core/desktop_lyric.dart' show setDesktopLyricAlpha;
import 'desktop_lyric_slider.dart';

class TextOpacity extends DesktopLyricSlider {
  const TextOpacity({super.key})
      : super(settingKey: 'desktopLyric.style.opacity', titleKey: 'setting_lyric_desktop_text_opacity', min: 10, max: 100, step: 2, apply: setDesktopLyricAlpha);
}
