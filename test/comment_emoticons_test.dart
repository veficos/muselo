import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/screens/comment/emoticons.dart';

void main() {
  test('known bracket emoticons become emoji', () {
    expect(replaceCommentEmoticons('太[难顶]了[呲牙]'), '太😣了😁');
    expect(replaceCommentEmoticons('[Doge][doge]'), '🐶🐶');
  });
  test('NetEase 多多 series falls back to the base name', () {
    expect(replaceCommentEmoticons('[多多大笑][多多比耶]'), '😃✌️');
  });
  test('unknown names and plain brackets stay as text', () {
    expect(replaceCommentEmoticons('[不存在的表情] [1] [a][b]'), '[不存在的表情] [1] [a][b]');
    expect(replaceCommentEmoticons('没有表情'), '没有表情');
    expect(replaceCommentEmoticons('[一二三四五六七八九]'), '[一二三四五六七八九]');
  });
}
