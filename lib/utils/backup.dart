import '../models/types.dart';
import 'index.dart';

List<MusicInfo> readBackupSongList(dynamic value) {
  if (value is! List) throw const FormatException('Backup songs must be a list');
  if (value.any((item) => item == null)) {
    throw const FormatException('Backup contains a null song');
  }
  return asMapList(value);
}

void _checkQualityData(dynamic qualities, dynamic entries) {
  if (qualities == null) throw const FormatException('Backup quality data is missing');
  if (qualities is Map && needsLegacyQualityConversion(qualities) && entries is! List) {
    throw const FormatException('Backup quality entries must be a list');
  }
}

List<MusicInfo> convertLegacyBackupSongs(dynamic value) {
  final songs = readBackupSongList(value);
  for (final song in songs) {
    if (song['source'] != 'local') _checkQualityData(song['_types'], song['types']);
  }
  return filterMusicList(songs.map(toNewMusicInfo).toList());
}

void validateBackupSongQualities(List<MusicInfo> songs) {
  for (final song in songs) {
    if (song['source'] == 'local' || song['source'] == 'cloud') continue;
    if (song['meta'] == null) throw const FormatException('Backup metadata is missing');
    final meta = asMap(song['meta']);
    _checkQualityData(meta['_qualitys'], meta['qualitys']);
  }
}

List<MusicInfo> convertBackupSongs(dynamic value) {
  final songs = filterMusicList(readBackupSongList(value));
  validateBackupSongQualities(songs);
  return songs.map(fixNewMusicInfoQuality).toList();
}
