import '../../../config/constant.dart';
import '../../../config/legacy_values.dart';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/legacy_string.dart';
import '../../../store/player/state.dart';
import '../../../utils/index.dart';
import '../../music/utils.dart';
import '../../player/player.dart';
import '../../player/temp_play_list.dart';
import 'utils.dart';

const _base = [
  VerifyRule('name', types: ['string'], required: true, max: 200),
  VerifyRule('singer', types: ['string'], required: true, max: 200),
  VerifyRule('source', types: ['string'], required: true),
  VerifyRule('songmid', types: ['string', 'number'], max: 64, required: true),
  VerifyRule('img', types: ['string'], max: 1024),
  VerifyRule('albumId', types: ['string', 'number'], max: 64),
  VerifyRule('interval', types: ['string'], max: 64),
  VerifyRule('albumName', types: ['string'], max: 64),
  VerifyRule('types', types: ['object'], required: true),
];

Map<String, dynamic> _filterInfoByPlayMusic(dynamic musicInfo) {
  final source = linkProperty(musicInfo, 'source');
  List<VerifyRule> rules;
  switch (source) {
    case 'kw':
    case 'wy':
      rules = _base;
    case 'kg':
      rules = [..._base.take(7), const VerifyRule('_interval', types: ['number'], max: 64), ..._base.skip(7), const VerifyRule('hash', types: ['string'], required: true, max: 64)];
    case 'tx':
      rules = [..._base, const VerifyRule('strMediaMid', types: ['string'], required: true, max: 64), const VerifyRule('albumMid', types: ['string'], max: 64)];
    case 'mg':
      rules = [
        ..._base,
        const VerifyRule('copyrightId', types: ['string', 'number'], required: true, max: 64),
        const VerifyRule('lrcUrl', types: ['string'], max: 1024),
        const VerifyRule('trcUrl', types: ['string'], max: 1024),
        const VerifyRule('mrcUrl', types: ['string'], max: 1024),
      ];
    default:
      throw Exception('Unknown source: ${legacyString(source)}');
  }
  final info = dataVerify(rules, musicInfo);
  info['types'] = qualityFilter(info['source'] as String, info['types']);
  return info;
}

void _handlePlayMusic(Map<String, dynamic> params) {
  final raw = _filterInfoByPlayMusic(legacyProperty(params, 'data'));
  final types = <String, dynamic>{};
  for (final t in raw['types'] as List) {
    types[t['type'] as String] = {'size': t['size']};
  }
  final musicInfo = toNewMusicInfo({
    ...raw,
    'singer': decodeName(raw['singer']),
    'name': decodeName(raw['name']),
    'albumName': decodeName(raw['albumName']),
    'otherSource': null,
    '_types': types,
    'typeUrl': {},
  });
  final isPlaying = legacyTruthy(legacyProperty(playerState.playMusicInfo, 'musicInfo'));
  addTempPlayList([
    {'listId': ListIds.playLater, 'musicInfo': musicInfo, 'isTop': true}
  ]);
  if (isPlaying) playNext();
}

Map<String, dynamic> _verifyInfo(dynamic info) => dataVerify(const [
      VerifyRule('name', types: ['string'], required: true, max: 200),
      VerifyRule('singer', types: ['string'], max: 200),
      VerifyRule('albumName', types: ['string'], max: 64),
      VerifyRule('interval', types: ['string'], max: 64),
      VerifyRule('playLater', types: ['boolean']),
    ], info);

Future<void> _handleSearchPlayMusic(Map<String, dynamic> params) async {
  final paths = (params['paths'] as List?)?.cast<String>() ?? const [];
  dynamic info;
  if (paths.isNotEmpty) {
    var name = legacyTrim(paths[0]);
    var singer = '';
    if (name.contains('-')) {
      final parts = name.split('-').map(legacyTrim).toList();
      name = parts[0];
      singer = parts.length > 1 ? parts[1] : '';
    }
    info = {'name': name, 'singer': singer};
  } else {
    info = legacyProperty(params, 'data');
  }
  final v = _verifyInfo(info);
  final name = v['name'];
  if (!legacyTruthy(name)) return;
  final singer = legacyTruthy(v['singer']) ? v['singer'] : '';
  final albumName = legacyTruthy(v['albumName']) ? v['albumName'] : '';
  final interval = legacyTruthy(v['interval']) ? v['interval'] : null;
  final musicList = await getOtherSource({
    'name': name,
    'singer': singer,
    'interval': interval,
    'meta': {'albumName': albumName},
    'source': 'local',
    'id': 'sp_${name}_s${singer}_a${albumName}_i${interval ?? ''}',
  });
  if (musicList.isNotEmpty) {
    final musicInfo = musicList[0];
    final isPlaying = legacyTruthy(legacyProperty(playerState.playMusicInfo, 'musicInfo'));
    if (v['playLater'] == true) {
      addTempPlayList([
        {'listId': ListIds.playLater, 'musicInfo': musicInfo}
      ]);
    } else {
      addTempPlayList([
        {'listId': ListIds.playLater, 'musicInfo': musicInfo, 'isTop': true}
      ]);
      if (isPlaying) playNext();
    }
  }
}

Future<void> handleMusicAction(String action, Map<String, dynamic> info) async {
  switch (action) {
    case 'play':
      _handlePlayMusic(info);
    case 'searchPlay':
      await _handleSearchPlayMusic(info);
  }
}
