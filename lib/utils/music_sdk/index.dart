import '../../config/legacy_values.dart';
import '../legacy_undefined.dart';
import '../legacy_string.dart' show legacyString, legacyJsonEqual;
import '../native_modules/locale.dart' as native_locale;
import 'base.dart';
import 'platform.dart';
import 'version_chars.dart';

export 'base.dart';
export 'platform.dart' show ScriptMusicSource, waitPlatformSources;

/// 在线平台的标识。
class SourceInfo {
  final String id;
  const SourceInfo(this.id);
}

/// 全部在线平台，顺序即界面展示与搜索的顺序。
const sources = [
  SourceInfo('kw'),
  SourceInfo('kg'),
  SourceInfo('tx'),
  SourceInfo('wy'),
  SourceInfo('mg'),
  SourceInfo('bi'),
  SourceInfo('ty'),
  SourceInfo('bs'),
  SourceInfo('yt'),
  SourceInfo('qt'),
  SourceInfo('et'),
];

/// 平台 id → 平台实现。所有接口都由平台源脚本提供（见 platform.dart）；没有平台源时这些平台只能播放、不能浏览。
final Map<String, MusicSource> musicSdk = {
  for (final s in sources) s.id: ScriptMusicSource(s.id),
};

/// 是否至少有一个平台由平台源提供；首页歌单、排行榜与在线搜索据此决定是否显示。
bool get hasPlatformSource => sources.any((s) => (musicSdk[s.id] as ScriptMusicSource).def != null);

// 哔哩哔哩（含 B站听书）的音频 CDN 要求带 Referer（缺少时返回 403），播放与下载都必须带上。
const _biMediaHeaders = {
  'Referer': 'https://www.bilibili.com/',
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
};

/// 播放、下载 [source] 平台音频时必须带的请求头；不需要时为 null。
Map<String, String>? sourceMediaHeaders(dynamic source) => source == 'bi' || source == 'bs' ? _biMediaHeaders : null;

/// 歌曲在平台网站上的详情页地址；平台不支持或为空时返回 null。
String? getMusicDetailPageUrl(String source, Map<String, dynamic> songInfo) {
  final url = musicSdk[source]?.getMusicDetailPageUrl(songInfo);
  return url == null || url.isEmpty ? null : url;
}

/// 用「歌名 歌手」在除 [source] 之外的平台并发搜索第一页，返回各平台的原始搜索结果；失败的平台被忽略。
Future<List<Map<String, dynamic>>> searchMusic({
  required dynamic name,
  dynamic singer = legacyUndefined,
  dynamic source = legacyUndefined,
  int limit = 25,
}) async {
  final musicName = name is String ? legacyTrim(name) : name;
  final tasks = <Future<Map<String, dynamic>?>>[];
  // 哔哩哔哩的结果是视频标题、几个有声书平台的结果是整本书，自动换源时容易匹配错，只在手动换源里出现。
  const excludeSource = ['bi', 'bs', 'yt', 'qt', 'et'];
  for (final s in sources) {
    final sdk = musicSdk[s.id];
    if (sdk?.musicSearch == null ||
        legacyJsonEqual(s.id, source) ||
        excludeSource.contains(s.id)) {
      continue;
    }
    tasks.add(
      sdk!.musicSearch!
          .search(
            legacyTrim(
              '${legacyString(musicName)} ${legacyTruthy(singer) ? legacyString(singer) : ''}',
            ),
            1,
            limit,
          )
          .then<Map<String, dynamic>?>((v) => v)
          .catchError((_) => null),
    );
  }
  return (await Future.wait(tasks)).whereType<Map<String, dynamic>>().toList();
}

/// 逐平台搜索：每个可搜索的平台各返回一个 Future（结果为旧格式歌曲列表，失败时抛出），
/// 换源面板据此先显示先返回的平台，不必等最慢的那个。[only] 非空时只搜该平台。
Map<String, Future<List<Map<String, dynamic>>>> searchMusicEachSource({
  required String name,
  String singer = '',
  int limit = 25,
  String? only,
}) {
  final keyword = legacyTrim('${legacyTrim(name)} $singer');
  return {
    for (final s in sources)
      if (musicSdk[s.id]?.musicSearch != null && (only == null || only == s.id))
        s.id: musicSdk[s.id]!.musicSearch!.search(keyword, 1, limit).then((v) {
          final list = v['list'];
          return list is List ? [for (final item in list) Map<String, dynamic>.from(item as Map)] : <Map<String, dynamic>>[];
        }),
  };
}

/// 在其他平台中查找同一首歌（自动换源用），返回按匹配程度排序的旧格式 musicInfo 列表，每个平台至多一首。
///
/// 比较前对歌名、歌手、专辑去掉空白与标点并转小写，多位歌手按本地化排序后统一连接。
/// 时长相差超过 5 秒的候选直接排除；歌名中的版本标记字符（见 version_chars.dart）必须一致。
/// 每个平台依次按「歌名相同且歌手包含」→「歌手相同且歌名包含」→「专辑、歌手、歌名都吻合」挑选一首，
/// 再按歌手、歌名、时长、专辑的吻合程度对结果分档排序。
Future<List<Map<String, dynamic>>> findMusic(
  Map<String, dynamic> musicInfo,
) async {
  final name = legacyProperty(musicInfo, 'name');
  final singer = legacyProperty(musicInfo, 'singer');
  final albumName = legacyProperty(musicInfo, 'albumName');
  final interval = legacyProperty(musicInfo, 'interval');
  final sourceId = legacyProperty(musicInfo, 'source');
  final lists = await searchMusic(
    name: name,
    singer: singer,
    source: sourceId,
    limit: 25,
  );

  final singersRxp = RegExp(r'、|&|;|；|/|,|，|\|');
  final sortedSingers = <String, Future<String>>{};
  Future<dynamic> sortSingle(dynamic value) async {
    if (!singersRxp.hasMatch(legacyString(value))) {
      return legacyTruthy(value) ? value : '';
    }
    if (value is! String) throw ArgumentError('singer.split is not a function');
    return sortedSingers.putIfAbsent(value, () async {
      final parts = value.split(singersRxp);
      final order = await native_locale.sortOrder(parts);
      return order.map((i) => parts[i]).join('、');
    });
  }

  Future<String> lower(String value) async => value.toLowerCase();
  num getIntv(dynamic value) {
    if (!legacyTruthy(value)) return 0;
    if (value is! String)
      throw ArgumentError('interval.split is not a function');
    final parts = value.split(':');
    double interval = 0, unit = 1;
    while (parts.isNotEmpty) {
      interval += legacyParseInt(parts.removeLast()) * unit;
      unit *= 60;
    }
    return interval;
  }

  dynamic trimStr(dynamic value) =>
      value is String ? legacyTrim(value) : (legacyTruthy(value) ? value : '');
  final filterRxp = RegExp(
    r"""\s|'|\.|,|，|&|"|、|\(|\)|（|）|`|~|-|<|>|\||/|\]|\[|!|！""",
  );
  String filterStr(dynamic value) => value is String
      ? value.replaceAll(filterRxp, '')
      : legacyString(legacyTruthy(value) ? value : '');

  final fMusicName = await lower(filterStr(name));
  final fSinger = await lower(filterStr(await sortSingle(singer)));
  final fAlbumName = await lower(filterStr(albumName));
  final fInterval = getIntv(interval);
  bool isEqualsInterval(num intv) =>
      ((legacyTruthy(fInterval) ? fInterval : intv) -
              (legacyTruthy(intv) ? intv : fInterval))
          .abs() <=
      5;

  bool isEqualsVersionMusicNameChar(String name) {
    for (final char in versionChars) {
      if (name.contains(char) != fMusicName.contains(char)) return false;
    }
    return true;
  }

  bool isIncludesName(String name) =>
      (fMusicName.contains(name) || name.contains(fMusicName)) &&
      isEqualsVersionMusicNameChar(name);
  bool isIncludesSinger(String singer) => fSinger.isNotEmpty
      ? (fSinger.contains(singer) || singer.contains(fSinger))
      : true;
  bool isEqualsAlbum(String album) =>
      fAlbumName.isNotEmpty ? fAlbumName == album : true;

  final result = <Map<String, dynamic>>[];
  for (final source in lists) {
    final rawList = legacyProperty(source, 'list');
    final List list;
    if (rawList is List) {
      list = rawList;
    } else if (rawList is String) {
      list = [];
    } else {
      throw ArgumentError('source.list is not a song collection');
    }
    Map<String, dynamic>? found;
    for (final entry in list) {
      final item = entry as Map<String, dynamic>;
      item['name'] = trimStr(legacyProperty(item, 'name'));
      item['singer'] = trimStr(legacyProperty(item, 'singer'));
      item['fSinger'] = filterStr(
        await lower(await sortSingle(item['singer']) as String),
      );
      item['fMusicName'] = filterStr(
        await lower(
          legacyString(legacyNullish(item['name']) ? '' : item['name']),
        ),
      );
      final album = legacyProperty(item, 'albumName');
      item['fAlbumName'] = filterStr(
        await lower(legacyString(legacyNullish(album) ? '' : album)),
      );
      item['fInterval'] = getIntv(legacyProperty(item, 'interval'));
      if (!isEqualsInterval(item['fInterval'] as num)) {
        item['name'] = null;
        continue;
      }
      if (item['fMusicName'] == fMusicName &&
          isIncludesSinger(item['fSinger'] as String)) {
        found = item;
        break;
      }
    }
    if (found == null) {
      for (final item in list) {
        if (item['name'] == null) continue;
        if (item['fSinger'] == fSinger &&
            isIncludesName(item['fMusicName'] as String)) {
          found = item;
          break;
        }
      }
    }
    if (found == null) {
      for (final item in list) {
        if (item['name'] == null) continue;
        if (isEqualsAlbum(item['fAlbumName'] as String) &&
            isIncludesSinger(item['fSinger'] as String) &&
            isIncludesName(item['fMusicName'] as String)) {
          found = item;
          break;
        }
      }
    }
    if (found != null) result.add(found);
  }

  void clean(Map<String, dynamic> item) {
    item.remove('fSinger');
    item.remove('fMusicName');
    item.remove('fAlbumName');
    item.remove('fInterval');
  }

  List<Map<String, dynamic>> sortMusic(
    List<Map<String, dynamic>> arr,
    bool Function(Map<String, dynamic>) callback,
  ) {
    final tempResult = <Map<String, dynamic>>[];
    for (var i = arr.length - 1; i > -1; i--) {
      final item = arr[i];
      if (callback(item)) {
        clean(item);
        tempResult.add(item);
        arr.removeAt(i);
      }
    }
    return tempResult.reversed.toList();
  }

  final newResult = <Map<String, dynamic>>[];
  if (result.isNotEmpty) {
    newResult.addAll(
      sortMusic(
        result,
        (item) =>
            item['fSinger'] == fSinger &&
            item['fMusicName'] == fMusicName &&
            legacyJsonEqual(legacyProperty(item, 'interval'), interval),
      ),
    );
    newResult.addAll(
      sortMusic(
        result,
        (item) =>
            item['fMusicName'] == fMusicName &&
            item['fSinger'] == fSinger &&
            item['fAlbumName'] == fAlbumName,
      ),
    );
    newResult.addAll(
      sortMusic(
        result,
        (item) =>
            item['fSinger'] == fSinger && item['fMusicName'] == fMusicName,
      ),
    );
    newResult.addAll(
      sortMusic(
        result,
        (item) =>
            item['fMusicName'] == fMusicName &&
            legacyJsonEqual(legacyProperty(item, 'interval'), interval),
      ),
    );
    newResult.addAll(
      sortMusic(
        result,
        (item) =>
            item['fSinger'] == fSinger &&
            legacyJsonEqual(legacyProperty(item, 'interval'), interval),
      ),
    );
    newResult.addAll(
      sortMusic(
        result,
        (item) => legacyJsonEqual(legacyProperty(item, 'interval'), interval),
      ),
    );
    newResult.addAll(
      sortMusic(result, (item) => item['fMusicName'] == fMusicName),
    );
    newResult.addAll(sortMusic(result, (item) => item['fSinger'] == fSinger));
    newResult.addAll(
      sortMusic(result, (item) => item['fAlbumName'] == fAlbumName),
    );
    for (final item in result) {
      clean(item);
    }
    newResult.addAll(result);
  }
  return newResult;
}
