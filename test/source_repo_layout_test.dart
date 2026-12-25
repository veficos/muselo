import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/source_repo.dart';

// 源仓库布局测试：按类型分目录与平铺两种布局的脚本挑选，以及仓库链接与脚本直链的区分。

void main() {
  test('kind layout picks scripts by kind and strips the kind folder', () {
    final all = {'music/kw': 'a', 'audio/api.bilibili.com': 'b', 'platform/platform-kw': 'c', 'theme/dusk': 'd', 'equalizer/loudness': 'e'};
    expect(isKindLayout(all), isTrue);
    expect(repoScriptsOfKinds(all, {'music', 'audio', 'platform'}), {'kw': 'a', 'api.bilibili.com': 'b', 'platform-kw': 'c'});
    expect(repoScriptsOfKinds(all, {'theme'}), {'dusk': 'd'});
    expect(repoScriptsOfKinds(all, {'equalizer'}, flat: true), {'loudness': 'e'});
  });

  test('flat layout is returned whole only for custom sources', () {
    final all = {'kw': 'a', 'bass-boost': 'b'};
    expect(isKindLayout(all), isFalse);
    expect(repoScriptsOfKinds(all, {'equalizer'}), isEmpty);
    expect(repoScriptsOfKinds(all, {'music', 'audio', 'platform'}, flat: true), all);
  });

  test('repo links are told apart from script links', () {
    for (final url in [
      'https://gitee.com/veficos/muselo-source.git',
      'https://gitee.com/veficos/muselo-source',
      'https://github.com/owner/repo/tree/main',
      'https://gitlab.com/group/sub/repo/-/tree/main',
      'https://git.example.org/owner/repo.git',
    ]) {
      expect(looksLikeRepoUrl(url), isTrue, reason: url);
    }
    for (final url in [
      'https://gitee.com/veficos/muselo-source/raw/main/music/kw/latest.js',
      'https://github.com/owner/repo/blob/main/latest.js',
      'https://example.com/scripts/latest.js',
      'https://example.com/owner/repo',
      'https://github.com/owner',
      'https://cdn.example.com/a/b/source.js',
    ]) {
      expect(looksLikeRepoUrl(url), isFalse, reason: url);
    }
  });
}
