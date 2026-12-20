import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/desktop/song_row.dart';
import 'package:muselo/desktop/song_table.dart';

void main() {
  group('column widths', () {
    test('parse / serialize round trip, ignores junk', () {
      final all = parseDesktopTrackColumnWidths('mylist=artist:180,album:150.4;bad;online=fileName:220,nope:3,album:x');
      expect(all['mylist'], {DesktopTrackField.artist: 180.0, DesktopTrackField.album: 150.4});
      expect(all['online'], {DesktopTrackField.fileName: 220.0});
      expect(serializeDesktopTrackColumnWidths(all), 'mylist=artist:180,album:150;online=fileName:220');
      expect(parseDesktopTrackColumnWidths(null), isEmpty);
    });

    const cols = DesktopTrackColumns(artist: true, album: true, time: true);

    test('unresized columns share the width 5:3:3 and fill the row exactly', () {
      final g = DesktopTrackGeometry.of(1000, cols);
      final avail = 1000 - 44 - 64 - 40 - 32;
      expect(g.title, closeTo(avail * 5 / 11, 0.001));
      expect(g.widths[DesktopTrackField.artist], closeTo(avail * 3 / 11, 0.001));
      expect(g.title + g.widths.values.reduce((a, b) => a + b), closeTo(avail, 0.001));
      expect(g.startOf(DesktopTrackField.artist), closeTo(44 + g.title + 16, 0.001));
    });

    test('remembered widths are used; title keeps its minimum without overflow', () {
      const wide = DesktopTrackColumns(
        artist: true,
        album: true,
        time: true,
        widths: {DesktopTrackField.artist: 600, DesktopTrackField.album: 600},
      );
      final g = DesktopTrackGeometry.of(900, wide);
      final avail = 900 - 44 - 64 - 40 - 32;
      expect(g.title, closeTo(160, 0.001));
      expect(g.title + g.widths.values.reduce((a, b) => a + b), closeTo(avail, 0.001));
      // 极窄：整体缩小，不出现负宽度。
      final tiny = DesktopTrackGeometry.of(200, wide);
      expect(tiny.title, greaterThanOrEqualTo(0));
      expect(tiny.widths.values.every((w) => w >= 0), isTrue);
    });

    test('minimum widths are enforced', () {
      const narrow = DesktopTrackColumns(artist: true, album: false, time: false, widths: {DesktopTrackField.artist: 10});
      expect(DesktopTrackGeometry.of(1000, narrow).widths[DesktopTrackField.artist], 72);
    });
  });

  group('highlight selection', () {
    final a = <String, dynamic>{'id': 'a'};
    final b = <String, dynamic>{'id': 'b'};
    final c = <String, dynamic>{'id': 'c'};
    final d = <String, dynamic>{'id': 'd'};
    final rows = <Object>[a, b, c, d];

    test('click, toggle, range from anchor, select all', () {
      final s = DesktopSongSelection();
      s.selectOnly(b);
      expect(s.itemsInOrder(rows), [b]);
      s.toggle(d);
      expect(s.itemsInOrder(rows), [b, d]);
      s.toggle(b);
      expect(s.itemsInOrder(rows), [d]);
      // 起点是最近一次 ⌘ 单击的 b；Shift 单击 a 选中 a..b，再 Shift 单击 c 替换为 b..c。
      s.toggle(b);
      s.extendTo(a, rows);
      expect(s.itemsInOrder(rows), [a, b]);
      s.extendTo(c, rows);
      expect(s.itemsInOrder(rows), [b, c]);
      s.selectAll(rows);
      expect(s.length, 4);
      s.clear();
      expect(s.isEmpty, isTrue);
    });

    test('identity, not equality', () {
      final s = DesktopSongSelection()..selectOnly(a);
      expect(s.contains(<String, dynamic>{'id': 'a'}), isFalse);
      expect(s.contains(a), isTrue);
    });

    test('range without display order just adds', () {
      final s = DesktopSongSelection()..selectOnly(a);
      s.extendTo(c, null);
      expect(s.itemsInOrder(rows), [a, c]);
    });
  });
}
