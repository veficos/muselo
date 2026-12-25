import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/mini_xml.dart';

void main() {
  test('parses elements, entities, CDATA and skips markup', () {
    final root = parseMiniXml('''<?xml version="1.0"?>
<!DOCTYPE x><!-- c <b> -->
<D:multistatus xmlns:D="DAV:" a='1>2'>
  <D:href>/a&amp;b/&#x6B4C;&#27468;</D:href><x/><y><![CDATA[<raw>]]></y>
</D:multistatus>''');
    expect(root.localName, 'multistatus');
    expect(root.named('href').single.innerText, '/a&b/歌歌');
    expect(root.named('x').single.children, isEmpty);
    expect(root.named('y').single.innerText, '<raw>');
  });

  test('rejects broken documents', () {
    for (final bad in ['<a><b></a>', '<a>', '<a></a><b></b>', 'text', '<a attr="x></a>']) {
      expect(() => parseMiniXml(bad), throwsFormatException, reason: bad);
    }
  });
}
