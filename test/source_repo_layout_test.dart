import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/music_repo.dart';

void main() {
  test('kind layout picks scripts by kind and strips the kind folder', () {
    final all = {'music/kw': 'a', 'audio/api.bilibili.com': 'b', 'platform/platform-kw': 'c', 'theme/dusk': 'd', 'equalizer/loudness': 'e'};
    expect(isKindLayout(all), isTrue);
    expect(repoScriptsOfKinds(all, {'music', 'audio', 'platform'}), {'kw': 'a', 'api.bilibili.com': 'b', 'platform-kw': 'c'});
    expect(repoScriptsOfKinds(all, {'theme'}), {'dusk': 'd'});
    expect(repoScriptsOfKinds(all, {'equalizer'}, legacy: true), {'loudness': 'e'});
  });

  test('flat layout is returned whole only for legacy callers', () {
    final all = {'kw': 'a', 'bass-boost': 'b'};
    expect(isKindLayout(all), isFalse);
    expect(repoScriptsOfKinds(all, {'equalizer'}), isEmpty);
    expect(repoScriptsOfKinds(all, {'equalizer'}, legacy: true), all);
  });
}
