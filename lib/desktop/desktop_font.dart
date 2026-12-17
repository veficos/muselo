import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show FontLoader, rootBundle;

/// 桌面版（Windows / Linux / macOS）统一使用的界面字体。
///
/// 三个平台的系统字体各不相同（Segoe UI + 微软雅黑、SF + 苹方、DejaVu / Noto），同一界面在三处的
/// 字形、字宽、行高都不一样，居中与对齐无法统一。桌面版因此随包附带一套字体：
/// 由 Noto Sans SC（SIL OFL 1.1）生成的 400 / 500 / 600 / 700 四个静态字重，裁成 GB2312、Big5
/// 常用字、假名与界面文案用到的字（约 1.1 万字，缺的字由系统字体补上），并重设了垂直度量——
/// 「中」与大写拉丁字母的视觉中心落在行框正中，文字在按钮、行、输入框里上下居中。
/// 生成脚本见 tool/fonts/build_desktop_font.py；字体资源只打进桌面包（pubspec 里的 platforms）。
const desktopFontFamily = 'Muselo Sans';

const _weights = ['Regular', 'Medium', 'SemiBold', 'Bold'];

/// 加载字体（runApp 之前调用）。失败时静默退回系统字体，返回是否可用。
Future<bool> loadDesktopFont() async {
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('assets/fonts/desktop/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['Muselo Sans (Noto Sans SC)'], text);
  });
  try {
    final loader = FontLoader(desktopFontFamily);
    for (final w in _weights) {
      loader.addFont(rootBundle.load('assets/fonts/desktop/MuseloSans-$w.otf'));
    }
    await loader.load();
    return true;
  } catch (_) {
    return false;
  }
}
