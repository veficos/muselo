import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/gbk.dart';

void main() {
  test('GBK round trip for common Chinese text', () {
    const text = '周杰伦 - 晴天（Live）·「叶惠美」';
    final bytes = gbkEncode(text);
    expect(bytes.take(4), [0xD6, 0xDC, 0xBD, 0xDC]); // 「周杰」的 GBK 编码
    expect(gbkDecode(bytes), text);
  });

  test('strict decode rejects bad and unfinished sequences', () {
    expect(() => gbkDecode([0xD6]), throwsFormatException);
    expect(() => gbkDecode([0x81, 0x7F]), throwsFormatException);
  });

  test('unmapped characters encode as the replacement code', () {
    expect(gbkEncode('😀'), [0xA7, 0xF6]);
  });
}
