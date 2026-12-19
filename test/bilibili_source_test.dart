import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/music_sdk/bi/utils.dart';
import 'package:muselo/utils/music_sdk/index.dart';
import 'package:muselo/utils/index.dart' show toNewMusicInfo, toOldMusicInfo;

void main() {
  test('duration accepts seconds and search-style minutes:seconds', () {
    expect(biSeconds(270), 270);
    expect(biSeconds('4:30'), 270);
    expect(biSeconds('419:2'), 419 * 60 + 2);
    expect(biSeconds(null), 0);
  });

  test('search titles lose highlight tags and entities', () {
    expect(biText('<em class="keyword">晴天</em> &amp; 周杰伦'), '晴天 & 周杰伦');
  });

  test('cover urls get https', () {
    expect(biImage('//i0.hdslb.com/a.jpg'), 'https://i0.hdslb.com/a.jpg');
    expect(biImage('http://i0.hdslb.com/a.jpg'), 'https://i0.hdslb.com/a.jpg');
  });

  test('songmid encodes bvid and optional part cid', () {
    expect(biParseSongmid('BV1Js411o76u'), ('BV1Js411o76u', null));
    expect(biParseSongmid('BV1Js411o76u_16950806'), ('BV1Js411o76u', '16950806'));
    expect(biParseSongmid('au15664'), ('au15664', null));
    final multi = biSong(bvid: 'BV1Js411o76u', aid: 810872, cid: 16950806, name: 'p2', singer: 'up', duration: 61);
    expect(multi['songmid'], 'BV1Js411o76u_16950806');
    expect(multi['interval'], '01:01');
  });

  test('aid survives the new/old music info round trip (comments need it)', () {
    final old = biSong(bvid: 'BV1Js411o76u', aid: 810872, name: 'n', singer: 's', img: '//x/a.jpg', duration: 10);
    final back = toOldMusicInfo(toNewMusicInfo(old));
    expect(back['aid'], '810872');
    expect(back['songmid'], 'BV1Js411o76u');
    expect(back['source'], 'bi');
  });

  test('bilibili media requests carry a Referer, other sources none', () {
    expect(sourceMediaHeaders('bi')?['Referer'], 'https://www.bilibili.com/');
    expect(sourceMediaHeaders('kw'), isNull);
    expect(musicSdk['bi']?.getMusicDetailPageUrl({'songmid': 'BV1Js411o76u_1'}), 'https://www.bilibili.com/video/BV1Js411o76u');
  });
}
