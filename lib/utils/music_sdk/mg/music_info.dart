import 'dart:async';

import '../../request.dart';
import '../../common.dart' show sizeFormate, formatPlayTime;
import '../../legacy_undefined.dart';
import '../../legacy_string.dart' show legacyString;
import '../../legacy_html_entities.dart' show legacyHtmlEntities;
import '../../index.dart' show decodeName;
import '../utils.dart' show formatSingerName, singerNameText;
import 'utils/index.dart';

Future<List<dynamic>> _createGetMusicInfosTask(List<dynamic> ids) {
  var list = ids;
  final tasks = <List<dynamic>>[];
  while (list.isNotEmpty) {
    tasks.add(list.sublist(0, list.length < 100 ? list.length : 100));
    if (list.length < 100) break;
    list = list.sublist(100);
  }
  const url =
      'https://c.musicapp.migu.cn/MIGUM2.0/v1.0/content/resourceinfo.do?resourceType=2';
  final requests = <Future<dynamic>>[];
  try {
    for (final task in tasks) {
      requests.add(
        createHttpFetch(
          url,
          RequestOptions(
            method: 'POST',
            form: {
              'resourceId': task
                  .map((id) => legacyNullish(id) ? '' : jsString(id))
                  .join('|'),
            },
          ),
        ).then((data) => legacyProperty(data, 'resource')),
      );
    }
  } catch (_) {
    for (final request in requests) {
      unawaited(
        request.then<void>((_) {}, onError: (Object e, StackTrace s) {}),
      );
    }
    rethrow;
  }
  return Future.wait(requests);
}

Map<String, dynamic> _filterTypes(dynamic formats) {
  final types = <Map<String, dynamic>>[];
  final typesMap = <String, dynamic>{};
  if (!legacyNullish(formats)) {
    if (formats is! List) {
      throw ArgumentError('formats.forEach is not a function');
    }
    for (final type in formats) {
      String size;
      switch (legacyProperty(type, 'formatType')) {
        case 'PQ':
          size = _formatSize(type);
          types.add({'type': '128k', 'size': size});
          typesMap['128k'] = {'size': size};
          break;
        case 'HQ':
          size = _formatSize(type);
          types.add({'type': '320k', 'size': size});
          typesMap['320k'] = {'size': size};
          break;
        case 'SQ':
          size = _formatSize(type);
          types.add({'type': 'flac', 'size': size});
          typesMap['flac'] = {'size': size};
          break;
        case 'ZQ':
          size = _formatSize(type);
          types.add({'type': 'flac24bit', 'size': size});
          typesMap['flac24bit'] = {'size': size};
          break;
      }
    }
  }
  return {'types': types, '_types': typesMap};
}

String _formatSize(dynamic type) {
  final size = legacyProperty(type, 'size');
  return sizeFormate(
    legacyNullish(size) ? legacyProperty(type, 'androidSize') : size,
  );
}

String _singer(dynamic value) =>
    formatSingerName(legacyNullish(value) ? null : value, 'name');

final _intervalRxp = RegExp(r'(\d\d:\d\d)$');

final _singerCapture = RegExp(
  '(${(legacyHtmlEntities.keys.where((key) => key.endsWith(';')).toList()..sort((a, b) => b.length.compareTo(a.length))).map(RegExp.escape).join('|')})'
  r'|&#(?:[0-9]+|[xX][a-fA-F0-9]+);?|&[0-9a-zA-Z]+',
);

String? _intervalAfterSinger(RegExpMatch? interval, String singerText) {
  if (interval == null) return null;
  if (singerText.contains('&')) {
    final captures = _singerCapture.allMatches(singerText);
    if (captures.isNotEmpty) {
      final name = captures.last.group(1);
      return name == null ? '' : name.substring(1, name.length - 1);
    }
  }
  return interval.group(1);
}

List<Map<String, dynamic>> filterMusicInfoList(dynamic rawList) {
  final ids = <dynamic>{};
  final list = <Map<String, dynamic>>[];
  if (rawList is! List) {
    throw ArgumentError('rawList.forEach is not a function');
  }
  for (final item in rawList) {
    final songId = legacyProperty(item, 'songId');
    if (!jsTruthy(songId) || ids.contains(songId)) continue;
    ids.add(songId);
    final t = _filterTypes(legacyProperty(item, 'newRateFormats'));

    final intervalMatch = _intervalRxp.firstMatch(
      legacyString(legacyProperty(item, 'length')),
    );
    final albumImgs = legacyProperty(item, 'albumImgs');
    final artists = legacyProperty(item, 'artists');
    final singerText = singerNameText(legacyNullish(artists) ? null : artists);
    final singer = decodeName(singerText);

    list.add({
      'singer': singer,
      'name': legacyProperty(item, 'songName'),
      'albumName': legacyProperty(item, 'album'),
      'albumId': legacyProperty(item, 'albumId'),
      'songmid': songId,
      'copyrightId': legacyProperty(item, 'copyrightId'),
      'source': 'mg',
      'interval': _intervalAfterSinger(intervalMatch, singerText),
      'img':
          !legacyNullish(albumImgs) &&
              jsTruthy(legacyProperty(albumImgs, 'length'))
          ? legacyProperty(legacyProperty(albumImgs, '0'), 'img')
          : null,
      'lrc': null,
      'lrcUrl': legacyProperty(item, 'lrcUrl'),
      'mrcUrl': legacyProperty(item, 'mrcUrl'),
      'trcUrl': legacyProperty(item, 'trcUrl'),
      'otherSource': null,
      'types': t['types'],
      '_types': t['_types'],
      'typeUrl': <String, dynamic>{},
    });
  }
  return list;
}

List<Map<String, dynamic>> filterMusicInfoListV5(dynamic rawList) {
  final ids = <dynamic>{};
  final list = <Map<String, dynamic>>[];
  if (rawList is! List) {
    throw ArgumentError('rawList.forEach is not a function');
  }
  for (final item in rawList) {
    final songId = legacyProperty(item, 'songId');
    if (!jsTruthy(songId) || ids.contains(songId)) continue;
    ids.add(songId);
    final t = _filterTypes(legacyProperty(item, 'audioFormats'));

    list.add({
      'singer': _singer(legacyProperty(item, 'singerList')),
      'name': legacyProperty(item, 'songName'),
      'albumName': legacyProperty(item, 'album'),
      'albumId': legacyProperty(item, 'albumId'),
      'songmid': songId,
      'copyrightId': legacyProperty(item, 'copyrightId'),
      'source': 'mg',
      'interval': formatPlayTime(legacyProperty(item, 'duration')),
      'img': jsOr(
        jsOr(
          jsOr(legacyProperty(item, 'img3'), legacyProperty(item, 'img2')),
          legacyProperty(item, 'img1'),
        ),
        null,
      ),
      'lrc': null,
      'lrcUrl': legacyProperty(item, 'lrcUrl'),
      'mrcUrl': legacyProperty(item, 'mrcUrl'),
      'trcUrl': legacyProperty(item, 'trcUrl'),
      'otherSource': null,
      'types': t['types'],
      '_types': t['_types'],
      'typeUrl': <String, dynamic>{},
    });
  }
  return list;
}

Future<dynamic> getMusicInfo(dynamic copyrightId) async {
  final data = await getMusicInfos([copyrightId]);
  return data.isNotEmpty ? data[0] : legacyUndefined;
}

Future<List<Map<String, dynamic>>> getMusicInfos(
  List<dynamic> copyrightIds,
) async {
  unawaited(
    _createGetMusicInfosTask(
      copyrightIds,
    ).then<void>((_) {}, onError: (Object error, StackTrace stack) {}),
  );
  return filterMusicInfoList(const []);
}
