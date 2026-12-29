import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/desktop/tray.dart';

void main() {
  test('tray icon is an asset path, or absolute inside the unpacked runtime of the single-file build', () {
    expect(trayIconPath(true, null), 'assets/desktop/tray/tray_icon.ico');
    expect(trayIconPath(false, ''), 'assets/desktop/tray/tray_icon.png');
    expect(
      trayIconPath(true, r'D:\Muselo\Cache\Runtime\0123456789abcdef'),
      r'D:\Muselo\Cache\Runtime\0123456789abcdef\data\flutter_assets\assets\desktop\tray\tray_icon.ico',
    );
  });
}
