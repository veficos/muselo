import '../../../../../../core/desktop_lyric.dart' show setDesktopLyricWidth;
import 'desktop_lyric_slider.dart';

class ViewWidth extends DesktopLyricSlider {
  const ViewWidth({super.key})
      : super(settingKey: 'desktopLyric.width', titleKey: 'setting_lyric_desktop_view_width', min: 10, max: 100, step: 1, apply: setDesktopLyricWidth);
}
