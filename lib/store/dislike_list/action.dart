import '../../config/constant.dart';
import '../../models/types.dart';
import '../../utils/dislike_manage.dart';
import 'event.dart';
import 'state.dart';

String _fix(dynamic s) => normalizeDislikeName(s?.toString() ?? '');

/// info: Muselo.Music.MusicInfo | Muselo.Download.ListItem
bool hasDislike(Map<String, dynamic> info) {
  if (info.containsKey('progress')) info = asMap(asMap(info['metadata'])['musicInfo']);
  final name = _fix(info['name']);
  final singer = _fix(info['singer']);
  return state.dislikeInfo.musicNames.contains(name) ||
      state.dislikeInfo.singerNames.contains(singer) ||
      state.dislikeInfo.names.contains('$name${SplitChar.dislikeName}$singer');
}

void setDislikeInfo(DislikeInfo dislikeInfo) {
  state.dislikeInfo.rules = dislikeInfo.rules;
  state.dislikeInfo.names = dislikeInfo.names;
  state.dislikeInfo.musicNames = dislikeInfo.musicNames;
  state.dislikeInfo.singerNames = dislikeInfo.singerNames;
  event.dislike_changed();
}
