import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/desktop/lyric/desktop_lyric_overlay.dart';
import 'package:muselo/plugins/lyric.dart' as lrc;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('desktop lyric follows play / pause anchors and line progress', () async {
    await lrc.init();
    lrc.setLyric('[00:01.00]one\n[00:03.00]two\n[00:05.00]three', '', '');
    final o = DesktopLyricOverlay.instance;
    await o.handle('setLyric', const []);
    expect(o.debugLine, -1);
    await o.handle('play', const [4000]);
    await o.handle('pause', const []);
    expect(o.debugLine, 1);
    expect(o.debugProgress, closeTo(0.5, 0.02));
    // 暂停后进度不再随时间推进。
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(o.debugProgress, closeTo(0.5, 0.02));
    await o.handle('play', const [5500]);
    await o.handle('pause', const []);
    expect(o.debugLine, 2);
    await o.handle('setLyric', const []);
    expect(o.debugLine, -1);
  });
}
