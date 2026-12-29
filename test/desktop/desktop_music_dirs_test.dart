import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/desktop_music_dirs.dart';

void main() {
  test('isSameOrInside matches the folder itself and its subfolders only', () {
    expect(isSameOrInside('/home/a/Music', '/home/a/Music'), isTrue);
    expect(isSameOrInside('/home/a/Music/Muselo', '/home/a/Music'), isTrue);
    expect(isSameOrInside('/home/a/Music2', '/home/a/Music'), isFalse);
    expect(isSameOrInside('/home/a', '/home/a/Music'), isFalse);
    expect(isSameOrInside('/x/y', '/'), isTrue);
  });
}
