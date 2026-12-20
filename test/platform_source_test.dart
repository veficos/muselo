import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/music_sdk/platform.dart' show platformDetailUrl;

void main() {
  group('platformDetailUrl', () {
    test('template string fills placeholders', () {
      expect(platformDetailUrl('https://x/song?id={songmid}', {'songmid': 123}), 'https://x/song?id=123');
    });
    test('before: cuts at separator', () {
      expect(platformDetailUrl('https://b/video/{songmid|before:_}', {'songmid': 'BV1x_2'}), 'https://b/video/BV1x');
      expect(platformDetailUrl('https://b/video/{songmid|before:_}', {'songmid': 'BV1x'}), 'https://b/video/BV1x');
    });
    test('rule list picks first matching when', () {
      final rule = [
        {'when': r'^ep', 'url': 'https://t/ep/{songmid}'},
        {'url': 'https://t/album/{albumId}'},
      ];
      expect(platformDetailUrl(rule, {'songmid': 'ep9'}), 'https://t/ep/ep9');
      expect(platformDetailUrl(rule, {'songmid': '9', 'albumId': 'a1'}), 'https://t/album/a1');
    });
    test('missing or empty rule gives null', () {
      expect(platformDetailUrl(null, {'songmid': '1'}), isNull);
      expect(platformDetailUrl('', {'songmid': '1'}), isNull);
      expect(platformDetailUrl([{'when': 'zzz', 'url': 'u'}], {'songmid': '1'}), isNull);
    });
  });
}
