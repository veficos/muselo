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
    muselo.audioScriptOrder = ['a1', 'a2'];
    muselo.setAudioScriptApis('a2', {'bi': 'from-a2', 'ty': 'from-a2'}, {'bi': ['320k'], 'ty': ['128k']});
    muselo.setAudioScriptApis('a1', {'ty': 'from-a1'}, {'ty': ['128k']});
    expect(muselo.apis['ty'], 'from-a1');
    expect(muselo.apis['bi'], 'from-a2');
    muselo.clearAudioScriptApis();
    expect(muselo.apis.containsKey('bi'), isFalse);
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
