import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/desktop/drop_import.dart';

void main() {
  test('classifyDroppedPaths splits folders, songs and unsupported files', () {
    final r = classifyDroppedPaths(
      ['/m/Album', '/m/a.mp3', '/m/b.FLAC', '/m/cover.jpg', '/m/c.ogg', '/m/.hidden.mp3'],
      (path) => path == '/m/Album',
    );
    expect(r.dirs, ['/m/Album']);
    expect(r.songs, ['/m/a.mp3', '/m/b.FLAC', '/m/c.ogg']);
    expect(r.skipped, 2);
  });

  test('droppedFolderListName uses the folder name', () {
    expect(droppedFolderListName('/home/u/Music/周杰伦'), '周杰伦');
    expect(droppedFolderListName('/home/u/Music/Live/'), 'Live');
    expect(droppedFolderListName('/'), '/');
  });
}
