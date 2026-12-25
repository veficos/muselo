import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/desktop/song_row.dart';
import 'package:muselo/desktop/song_table.dart';

// 桌面歌曲表格的列宽、列顺序与多选逻辑测试。下面断言里的常量是表格固定列宽（逻辑像素）：
// 序号 44、封面 42、时长 64，列间距 16。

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
      final avail = 1000 - 44 - 42 - 64 - 40 - 32;
      expect(g.title, closeTo(avail * 5 / 11, 0.001));
      expect(g.widths[DesktopTrackField.artist], closeTo(avail * 3 / 11, 0.001));
      expect(g.title + g.widths.values.reduce((a, b) => a + b), closeTo(avail, 0.001));
      // 封面列（宽 42）固定紧跟在序号列之后。
      expect(g.startOf(DesktopTrackField.artist), closeTo(44 + 42 + g.title + 16, 0.001));
    });

    test('remembered widths are used; title keeps its minimum without overflow', () {
      const wide = DesktopTrackColumns(
        artist: true,
        album: true,
        time: true,
        widths: {DesktopTrackField.artist: 600, DesktopTrackField.album: 600},
      );
      final g = DesktopTrackGeometry.of(900, wide);
      final avail = 900 - 44 - 42 - 64 - 40 - 32;
      expect(g.title, closeTo(120, 0.001));
      expect(g.title + g.widths.values.reduce((a, b) => a + b), closeTo(avail, 0.001));
      // 极窄时整体等比收缩，任何列都不能出现负宽度。
      final tiny = DesktopTrackGeometry.of(200, wide);
      expect(tiny.title, greaterThanOrEqualTo(0));
      expect(tiny.widths.values.every((w) => w >= 0), isTrue);
    });

    test('minimum widths are enforced', () {
      const narrow = DesktopTrackColumns(artist: true, album: false, time: false, widths: {DesktopTrackField.artist: 10});
      expect(DesktopTrackGeometry.of(1000, narrow).widths[DesktopTrackField.artist], 72);
    });
  });

  group('column order', () {
    const t = DesktopTrackField.title, ar = DesktopTrackField.artist, al = DesktopTrackField.album;
    const fn = DesktopTrackField.fileName, tm = DesktopTrackField.time;

    test('parse fills missing columns, drops junk and duplicates; default serializes to empty', () {
      expect(parseDesktopTrackColumnOrder(null), desktopTrackDefaultOrder);
      expect(parseDesktopTrackColumnOrder('time,nope,artist,time'), [tm, ar, t, al, fn]);
      expect(serializeDesktopTrackColumnOrder(desktopTrackDefaultOrder), '');
      expect(serializeDesktopTrackColumnOrder([fn, t]), 'fileName,title,artist,album,time');
    });

    test('move within visible columns keeps hidden ones in place', () {
      // 文件名列处于隐藏状态时，先把时长拖到最前，再把标题拖到最后。
      final visible = [t, ar, al, tm];
      final a = moveDesktopTrackColumn(desktopTrackDefaultOrder, visible, tm, 0);
      expect(a, [tm, t, ar, al, fn]);
      final b = moveDesktopTrackColumn(a, [tm, t, ar, al], t, 3);
      expect(b, [tm, ar, al, t, fn]);
    });

    test('geometry follows the order; total width does not depend on it', () {
      const base = DesktopTrackColumns(artist: true, album: true, time: true, fileName: true);
      const moved = DesktopTrackColumns(artist: true, album: true, time: true, fileName: true, order: [tm, fn, t, al, ar]);
      final a = DesktopTrackGeometry.of(1200, base);
      final b = DesktopTrackGeometry.of(1200, moved);
      expect(b.order, [tm, fn, t, al, ar]);
      expect(b.title, closeTo(a.title, 0.001));
      // 时长列紧跟序号和封面，与右侧列之间不加间距；封面列不跟着标题列移动。
      expect(b.startOf(tm), 44 + 42);
      expect(b.startOf(fn), 44 + 42 + 64);
      expect(b.startOf(t), closeTo(44 + 42 + 64 + b.widthOf(fn) + 16, 0.001));
      expect(b.resizableEdges, [(fn, t), (t, al), (al, ar)]);
      // 最后一列的右边缘与默认顺序一致，都铺满到「⋯」列为止。
      expect(b.startOf(ar) + b.widthOf(ar), closeTo(a.startOf(tm) + 64, 0.001));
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
      // 范围选择的锚点是最近一次 ⌘ 单击的 b：Shift 单击 a 选中 a..b，再 Shift 单击 c 则替换为 b..c。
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
