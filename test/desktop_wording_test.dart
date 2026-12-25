import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/lang/i18n.dart';

void main() {
  test('@desktop keys override their base key and are dropped', () {
    final out = desktopWording({
      'tip': '长按主题可以使用它',
      'tip@desktop': '右键主题可以打开设置',
      'other': 'x',
      // 普通键名里带 _desktop 的不是覆盖键
      'setting_lyric_desktop': '桌面歌词',
    });
    expect(out['tip'], '右键主题可以打开设置');
    expect(out.containsKey('tip@desktop'), isFalse);
    expect(out['other'], 'x');
    expect(out['setting_lyric_desktop'], '桌面歌词');
  });

  test('tap wording becomes click wording', () {
    final out = desktopWording({
      'cn': '轻点选择音乐源，点按 ⓘ 查看代码',
      'tw': '輕點選擇音樂源，點按 ⓘ 檢視',
      'en': 'Tap a source to use it. Tapping ⓘ shows code; tapped twice; taps',
      'keep': 'Laptop and tapestry stay',
    });
    expect(out['cn'], '点击选择音乐源，点击 ⓘ 查看代码');
    expect(out['tw'], '點擊選擇音樂源，點擊 ⓘ 檢視');
    expect(out['en'], 'Click a source to use it. Clicking ⓘ shows code; clicked twice; clicks');
    expect(out['keep'], 'Laptop and tapestry stay');
  });

  test('touch and hold is not rewritten automatically', () {
    final out = desktopWording({'a': '长按单条可复制'});
    expect(out['a'], '长按单条可复制');
  });
}
