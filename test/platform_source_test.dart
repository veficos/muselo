import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/config/constant.dart' show navMenus, pagerNavIds;
import 'package:muselo/config/migrate_setting.dart' show migrateSetting;
import 'package:muselo/core/platform_availability.dart';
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

  group('nav availability', () {
    tearDown(() => platformSourceInstalled.value = false);

    test('tabs never disappear without a platform source', () {
      platformSourceInstalled.value = false;
      expect(visibleNavMenus.map((m) => m.id), ['nav_songlist', 'nav_top', 'nav_love', 'nav_setting']);
      expect(needsPlatformSource('nav_songlist'), isTrue);
      expect(needsPlatformSource('nav_top'), isTrue);
      expect(needsPlatformSource('nav_search'), isTrue);
      expect(needsPlatformSource('nav_love'), isFalse);
      expect(needsPlatformSource('nav_setting'), isFalse);
    });

    test('no empty state once a platform source is installed', () {
      platformSourceInstalled.value = true;
      for (final id in pagerNavIds) {
        expect(needsPlatformSource(id), isFalse);
      }
    });

    test('tab bar has four tabs; search is a pager page left of home, not a tab', () {
      expect(navMenus.map((m) => m.id), ['nav_songlist', 'nav_top', 'nav_love', 'nav_setting']);
      expect(pagerNavIds, ['nav_search', ...navMenus.map((m) => m.id)]);
    });
  });

  group('homePageScroll migration', () {
    test('old default true is turned off once', () {
      final s = migrateSetting({'version': '2.2', 'common.homePageScroll': true});
      expect(s['common.homePageScroll'], isFalse);
      expect(s['common.homePageScrollOffDefault'], isTrue);
    });
    test('re-enabled after migration stays on', () {
      final s = migrateSetting({'version': '2.2', 'common.homePageScroll': true, 'common.homePageScrollOffDefault': true});
      expect(s['common.homePageScroll'], isTrue);
    });
  });

  group('equalizer / lyric seek default-on migration', () {
    test('old default off is turned on once', () {
      final s = migrateSetting({'version': '2.2', 'player.equalizer.enable': false, 'playDetail.isShowLyricProgressSetting': false});
      expect(s['player.equalizer.enable'], isTrue);
      expect(s['playDetail.isShowLyricProgressSetting'], isTrue);
      expect(s['common.eqLyricSeekOnDefault'], isTrue);
    });
    test('turned off after migration stays off', () {
      final s = migrateSetting({
        'version': '2.2',
        'player.equalizer.enable': false,
        'playDetail.isShowLyricProgressSetting': false,
        'common.eqLyricSeekOnDefault': true,
      });
      expect(s['player.equalizer.enable'], isFalse);
      expect(s['playDetail.isShowLyricProgressSetting'], isFalse);
    });
  });
}
