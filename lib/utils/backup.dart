import '../models/types.dart';
import 'index.dart';

// 备份文件中歌曲列表的读取与校验：数据不完整时抛 [FormatException]，让导入整体失败而不是导入残缺数据。

/// 校验备份中的歌曲数组：必须是列表且不含 null。
List<MusicInfo> readBackupSongList(dynamic value) {
  if (value is! List) throw const FormatException('Backup songs must be a list');
  if (value.any((item) => item == null)) {
    throw const FormatException('Backup contains a null song');
  }
  return asMapList(value);
}

// 需要旧版音质转换时，对应的音质条目必须是列表。
void _checkQualityData(dynamic qualities, dynamic entries) {
  if (qualities == null) throw const FormatException('Backup quality data is missing');
  if (qualities is Map && needsLegacyQualityConversion(qualities) && entries is! List) {
    throw const FormatException('Backup quality entries must be a list');
  }
}

/// 读取旧版格式的备份歌曲：校验在线歌曲的音质数据后转为新版 [MusicInfo] 并过滤无效项。
List<MusicInfo> convertLegacyBackupSongs(dynamic value) {
  final songs = readBackupSongList(value);
  for (final song in songs) {
    if (song['source'] != 'local') _checkQualityData(song['_types'], song['types']);
  }
  return filterMusicList(songs.map(toNewMusicInfo).toList());
}

/// 校验新版备份歌曲的 meta 与音质数据；本地和网盘歌曲没有音质信息，跳过。
void validateBackupSongQualities(List<MusicInfo> songs) {
  for (final song in songs) {
    if (song['source'] == 'local' || song['source'] == 'cloud') continue;
    if (song['meta'] == null) throw const FormatException('Backup metadata is missing');
    final meta = asMap(song['meta']);
    _checkQualityData(meta['_qualitys'], meta['qualitys']);
  }
}

/// 读取新版格式的备份歌曲：过滤、校验并修正音质字段。
List<MusicInfo> convertBackupSongs(dynamic value) {
  final songs = filterMusicList(readBackupSongList(value));
  validateBackupSongQualities(songs);
  return songs.map(fixNewMusicInfoQuality).toList();
}
