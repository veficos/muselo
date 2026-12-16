import 'music_info.dart';
import '../../legacy_undefined.dart' show legacyProperty;

class MgPic {
  Future<String> getPic(Map<String, dynamic> songInfo) async {
    final info = await getMusicInfo(legacyProperty(songInfo, 'songmid'));
    return legacyProperty(info, 'img');
  }
}

final pic = MgPic();
