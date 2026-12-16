import '../../../config/legacy_values.dart';
import '../../../utils/legacy_undefined.dart';
import 'play_songlist.dart';
import 'utils.dart';

({String source, String link, num? index}) parseSonglistLink(Map<String, dynamic> params) {
  final paths = (params['paths'] as List?)?.cast<String>() ?? const [];
  final data = params['data'];
  Map<String, dynamic> info;
  if (legacyTruthy(data)) {
    if (data is! Map) sourceVerify(null);
    info = Map<String, dynamic>.from(data as Map);
  } else {
    info = {'source': paths.isNotEmpty ? paths[0] : null, 'url': paths.length > 1 ? paths[1] : null, 'id': null};
    if (paths.length > 2) {
      final i = legacyParseInt(paths[2]);
      if (!i.isNaN) info['index'] = i;
    }
  }
  sourceVerify(info['source']);
  info = dataVerify(const [
    VerifyRule('source', types: ['string']),
    VerifyRule('id', types: ['string', 'number'], max: 64),
    VerifyRule('url', types: ['string'], max: 500),
    VerifyRule('index', types: ['number'], max: 1000000),
  ], info);
  if (!legacyTruthy(info['id']) && !legacyTruthy(info['url'])) throw Exception('id or url missing');
  final link = legacyNullish(info['id']) ? info['url'] : info['id'];
  return (
    source: info['source'] as String,
    link: link is num ? legacyNumberString(link) : link.toString(),
    index: legacyNullish(info['index']) ? null : info['index'] as num,
  );
}

Future<void> _handlePlaySonglist(Map<String, dynamic> params) async {
  final request = parseSonglistLink(params);
  await playSonglist(request.source, request.link, request.index);
}

Future<void> handleSonglistAction(String action, Map<String, dynamic> info) async {
  switch (action) {
    case 'play':
      await _handlePlaySonglist(info);
  }
}
