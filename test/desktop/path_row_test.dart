import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/desktop/path_row.dart';

void main() {
  test('splitDisplayPath keeps the folder name together with its separator', () {
    expect(splitDisplayPath(r'D:\Muselo\Plugins\music-source'), (r'D:\Muselo\Plugins', r'\music-source'));
    expect(splitDisplayPath('/home/u/.local/share/muselo/Plugins/'), ('/home/u/.local/share/muselo', '/Plugins'));
    expect(splitDisplayPath('/music'), ('', '/music'));
    expect(splitDisplayPath('/'), ('', '/'));
    expect(splitDisplayPath(r'C:\'), ('', r'C:\'));
    expect(splitDisplayPath('Music'), ('', 'Music'));
  });

  test('pathLeafName returns the last segment', () {
    expect(pathLeafName(r'D:\Muselo\Downloads\'), 'Downloads');
    expect(pathLeafName('/'), '/');
  });
}
