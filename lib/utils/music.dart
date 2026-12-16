import '../models/types.dart';
import 'fs.dart';
import 'legacy_undefined.dart';

Future<String> getLocalFilePath(MusicInfo musicInfo) async {
  final filePath = currentLocalPath(legacyProperty(legacyProperty(musicInfo, 'meta'), 'filePath') as String);
  if (await existsFile(filePath)) return filePath;
  return RegExp(r'/\d+$').hasMatch(filePath) ? filePath : '';
}
