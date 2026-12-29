import '../models/types.dart';
import 'fs.dart';
import 'legacy_undefined.dart';

/// 本地歌曲文件在当前设备上的路径；文件不存在时返回空串。
/// 以 `/数字` 结尾的路径（媒体库 id 形式）即使检测不到也原样返回。
Future<String> getLocalFilePath(MusicInfo musicInfo) async {
  final filePath = currentLocalPath(legacyProperty(legacyProperty(musicInfo, 'meta'), 'filePath') as String);
  if (await existsFile(filePath)) return filePath;
  return RegExp(r'/\d+$').hasMatch(filePath) ? filePath : '';
}
