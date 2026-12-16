import '../../request.dart';
import '../../legacy_string.dart';

Future<dynamic> getPic(Map<String, dynamic> songInfo) async {
  final r = await httpFetch(
    'http://artistpicserver.kuwo.cn/pic.web?corp=kuwo&type=rid_pic&pictype=500&size=500&rid=${legacyString(songInfo['songmid'])}',
  ).promise;
  final body = r.body;
  return RegExp(r'^http').hasMatch(legacyString(body)) ? body : null;
}
