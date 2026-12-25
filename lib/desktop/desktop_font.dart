import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show FontLoader, rootBundle;

/// 桌面版（Windows / Linux / macOS）统一使用的界面字体族名。
///
/// 三个平台的系统字体各不相同（Segoe UI + 微软雅黑、SF + 苹方、DejaVu / Noto），同一界面的字形、字宽、行高都不同，
/// 居中与对齐无法统一，所以桌面版随包附带一套字体：由 Noto Sans SC（SIL OFL 1.1）生成的可变字体
/// （wght 400–700，FontWeight 自动映射到 wght 轴），裁剪为 GB2312、Big5 常用字、假名及界面文案用字（约 1.1 万字，
/// 缺字由系统字体回退），并重设了垂直度量，使「中」和大写拉丁字母的视觉中心落在行框正中，按钮、行、输入框里的文字上下居中。
/// 生成脚本见 tool/fonts/build_desktop_font.py；字体资源只打进桌面包（见 pubspec 中的 platforms）。
const desktopFontFamily = 'Muselo Sans';

/// 注册字体许可证并加载字体，需在 runApp 之前调用。返回字体是否可用；失败时静默退回系统字体。
Future<bool> loadDesktopFont() async {
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('assets/fonts/desktop/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['Muselo Sans (Noto Sans SC)'], text);
  });
  try {
    await (FontLoader(desktopFontFamily)..addFont(rootBundle.load('assets/fonts/desktop/MuseloSans-VF.otf'))).load();
    return true;
  } catch (_) {
    return false;
  }
}
