import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/config/global_data.dart';
import 'package:muselo/core/api_source.dart' show resolveMusicApiSource;
import 'package:muselo/store/user_api/index.dart' as user_api;
import 'package:muselo/utils/music_sdk/api_source.dart';

void main() {
  test('bilibili and tingyou belong to the audio source, the rest to the music source', () {
    expect(userApiKindOfSource('bi'), 'audio');
    expect(userApiKindOfSource('ty'), 'audio');
    expect(userApiKindOfSource('kw'), 'music');
    expect(userApiKindOf({'type': 'audio'}), 'audio');
    expect(userApiKindOf({'type': ''}), 'music');
    expect(userApiKindOf(null), 'music');
  });

  test('each kind keeps its own apis and qualities, merged for lookup', () {
    muselo.setKindApis('music', {'kw': 1}, {'kw': ['128k']});
    muselo.setKindApis('audio', {'ty': 2}, {'ty': ['128k']});
    expect(muselo.apis.keys, containsAll(['kw', 'ty']));
    expect(muselo.qualityList.keys, containsAll(['kw', 'ty']));
    muselo.setKindApis('audio', {}, {});
    expect(muselo.apis.keys, ['kw']);
    expect(muselo.qualityList.containsKey('ty'), isFalse);
    muselo.setKindApis('music', {}, {});
  });

  test('init gates resolve per kind', () async {
    muselo.resetApiInit('audio');
    expect(muselo.apiInitResolved('audio'), isFalse);
    muselo.resolveApiInit('audio', true);
    expect(await muselo.apiInitFuture('audio'), true);
    expect(muselo.apiInitResolved('audio'), isTrue);
  });

  test('audio scripts run together; earlier scripts win a shared platform', () {
    muselo.scriptOrder['audio'] = ['a1', 'a2'];
    muselo.setScriptApis('audio', 'a2', {'bi': 'from-a2', 'ty': 'from-a2'}, {'bi': ['320k'], 'ty': ['128k']});
    muselo.setScriptApis('audio', 'a1', {'ty': 'from-a1'}, {'ty': ['128k']});
    expect(muselo.apis['ty'], 'from-a1');
    expect(muselo.apis['bi'], 'from-a2');
    muselo.clearScriptApis('audio');
    expect(muselo.apis.containsKey('bi'), isFalse);
  });

  test('platform scripts merge separately and never become play-url apis', () {
    final before = muselo.platformRevision.value;
    muselo.scriptOrder['platform'] = ['p1', 'p2'];
    muselo.setScriptApis('platform', 'p2', {'kw': 'kw-from-p2', 'tx': 'tx-from-p2'}, const {});
    muselo.setScriptApis('platform', 'p1', {'kw': 'kw-from-p1'}, const {});
    expect(muselo.platformApis['kw'], 'kw-from-p1');
    expect(muselo.platformApis['tx'], 'tx-from-p2');
    expect(muselo.apis.containsKey('kw'), isFalse);
    expect(muselo.platformRevision.value, greaterThan(before));
    muselo.clearScriptApis('platform');
    expect(muselo.platformApis, isEmpty);
  });

  group('resolveMusicApiSource', () {
    setUp(() {
      user_api.state.list = [
        {'id': 'user_api_a1', 'name': '听友FM', 'type': 'audio'},
        {'id': 'user_api_m1', 'name': 'M1', 'type': ''},
        {'id': 'user_api_a2', 'name': 'Bilibili', 'type': 'audio'},
      ];
    });

    test('an audio script chosen as music source (old builds) is replaced by the first music script', () {
      expect(resolveMusicApiSource('user_api_a1'), 'user_api_m1');
    });

    test('a deleted selection falls back to the first music script', () {
      expect(resolveMusicApiSource('user_api_gone'), 'user_api_m1');
    });

    test('valid and built-in selections are kept', () {
      expect(resolveMusicApiSource('user_api_m1'), 'user_api_m1');
      expect(resolveMusicApiSource(''), '');
    });
  });
}
