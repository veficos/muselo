import 'music_info.dart';
import '../../legacy_string.dart' show legacyJsonEqual;
import '../../legacy_undefined.dart' show legacyProperty;

Future<dynamic> getSongId(Map<String, dynamic> mInfo) async {
  final id = legacyProperty(mInfo, 'songmid');
  if (!legacyJsonEqual(id, legacyProperty(mInfo, 'copyrightId'))) return id;
  final musicInfo = await getMusicInfo(id);
  return legacyProperty(musicInfo, 'songmid');
}
