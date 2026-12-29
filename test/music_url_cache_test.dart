import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/music/url_cache.dart';

void main() {
  final now = DateTime.utc(2026, 12, 24, 12);
  int ms(DateTime t) => t.millisecondsSinceEpoch;
  int unix(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

  test('reads unix expiry from query parameters', () {
    final t = now.add(const Duration(hours: 1));
    expect(musicUrlExpiry('https://upos.bilivideo.com/a.m4s?deadline=${unix(t)}&os=x'), t);
    expect(musicUrlExpiry('https://cdn.example.com/a.mp3?Expires=${unix(t)}'), t);
    expect(musicUrlExpiry('https://cdn.example.com/a.mp3?expire=${ms(t)}'), t);
  });

  test('reads S3 and NetEase expiry', () {
    expect(
      musicUrlExpiry('https://s3.example.com/a.flac?X-Amz-Date=20261224T120000Z&X-Amz-Expires=600'),
      DateTime.utc(2026, 12, 24, 12, 10),
    );
    // 网易云 URL 路径里的时间戳是北京时间（UTC+8），解析结果要换算回 UTC。
    expect(
      musicUrlExpiry('http://m701.music.126.net/20261224203000/abcdef/jdymusic/obj/a.mp3'),
      DateTime.utc(2026, 12, 24, 12, 30),
    );
  });

  test('ignores numbers that are not timestamps', () {
    expect(musicUrlExpiry('https://cdn.example.com/a.mp3?e=12&expires=abc'), isNull);
    expect(musicUrlExpiry('https://cdn.example.com/2026/a.mp3'), isNull);
  });

  test('freshness uses the url expiry with a safety margin', () {
    final soon = now.add(const Duration(minutes: 2));
    final later = now.add(const Duration(minutes: 30));
    expect(musicUrlFresh('https://x.com/a.mp3?deadline=${unix(soon)}', ms(now), now: now), isFalse);
    expect(musicUrlFresh('https://x.com/a.mp3?deadline=${unix(later)}', null, now: now), isTrue);
  });

  test('urls without an expiry fall back to the save time', () {
    const url = 'https://x.com/a.mp3';
    expect(musicUrlFresh(url, ms(now.subtract(const Duration(minutes: 10))), now: now), isTrue);
    expect(musicUrlFresh(url, ms(now.subtract(musicUrlFallbackTtl + const Duration(minutes: 1))), now: now), isFalse);
    // 旧版本缓存没有记录保存时间，一律视为过期。
    expect(musicUrlFresh(url, null, now: now), isFalse);
  });
}
