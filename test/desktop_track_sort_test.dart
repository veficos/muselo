import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/desktop/song_table.dart';

Map<String, dynamic> _song(String name, String singer, String album, String interval, [String? path]) => {
      'id': name,
      'name': name,
      'singer': singer,
      'interval': interval,
      'meta': {'albumName': album, 'filePath': ?path},
    };

void main() {
  final songs = [
    _song('Zebra', 'alice', 'Moon', '03:05', '/m/z.mp3'),
    _song('apple', 'Charlie', '', '00:09', r'C:\m\a.flac'),
    _song('banana', 'Alice', 'abbey', '10:00'),
  ];

  test('sorts by text case-insensitively, empty values last, stable', () {
    expect(desktopTrackOrder(songs, const DesktopTrackSort(DesktopTrackField.title)), [1, 2, 0]);
    expect(desktopTrackOrder(songs, const DesktopTrackSort(DesktopTrackField.artist)), [0, 2, 1]);
    expect(desktopTrackOrder(songs, const DesktopTrackSort(DesktopTrackField.album)), [2, 0, 1]);
    expect(desktopTrackOrder(songs, const DesktopTrackSort(DesktopTrackField.album, descending: true)), [0, 2, 1]);
    expect(desktopTrackOrder(songs, null), [0, 1, 2]);
  });

  test('sorts time numerically', () {
    expect(desktopTrackOrder(songs, const DesktopTrackSort(DesktopTrackField.time)), [1, 0, 2]);
  });

  test('file name is the basename of the local path', () {
    expect(desktopTrackFileName(songs[0]), 'z.mp3');
    expect(desktopTrackFileName(songs[1]), 'a.flac');
    expect(desktopTrackFileName(songs[2]), '');
  });

  test('header click toggles ascending / descending only (default order is in the header menu)', () {
    final a = DesktopTrackSort.next(null, DesktopTrackField.album);
    expect(a, const DesktopTrackSort(DesktopTrackField.album));
    final d = DesktopTrackSort.next(a, DesktopTrackField.album);
    expect(d, const DesktopTrackSort(DesktopTrackField.album, descending: true));
    expect(DesktopTrackSort.next(d, DesktopTrackField.album), const DesktopTrackSort(DesktopTrackField.album));
    expect(DesktopTrackSort.next(d, DesktopTrackField.title), const DesktopTrackSort(DesktopTrackField.title));
  });
}
