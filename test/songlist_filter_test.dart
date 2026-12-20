import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/music_sdk/songlist_filter.dart';

void main() {
  const multi = {'t'};

  test('multi-select groups accumulate, single groups replace', () {
    var id = toggleFilterTag('', 't:11', multi);
    id = toggleFilterTag(id, 't:46', multi);
    id = toggleFilterTag(id, 's:popular', multi);
    expect(id, 't:11|t:46|s:popular');
    id = toggleFilterTag(id, 's:new', multi);
    expect(id, 't:11|t:46|s:new');
    expect(filterValuesOf(id, 't'), ['11', '46']);
    expect(filterValuesOf(id, 's'), ['new']);
  });

  test('tapping a selected tag clears it', () {
    expect(toggleFilterTag('t:11|s:new', 't:11', multi), 's:new');
    expect(toggleFilterTag('s:new', 's:new', multi), '');
  });

  test('legacy single tag ids are not treated as filter parts', () {
    expect(filterTagParts('c2t11'), isEmpty);
    expect(toggleFilterTag('c2t11', 't:11', multi), 't:11');
  });

  test('display name joins tag names in selection order', () {
    final info = {
      'tags': [
        {
          'list': [
            {'id': 't:11', 'name': '武侠小说'},
            {'id': 't:46', 'name': '玄幻奇幻'},
          ],
        },
        {
          'list': [
            {'id': 's:popular', 'name': '播放最多'},
          ],
        },
      ],
    };
    expect(filterTagName(info, 't:46|t:11|s:popular'), '玄幻奇幻、武侠小说、播放最多');
    expect(filterTagName(info, '', '全部'), '全部');
    expect(filterTagName(null, 't:46', '玄幻'), '玄幻');
  });
}
