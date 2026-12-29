import '../../config/constant.dart';
import '../../models/types.dart';
import '../../utils/dislike_manage.dart';
import 'event.dart';
import 'state.dart';

String _fix(dynamic s) => normalizeDislikeName(s?.toString() ?? '');

/// 歌曲是否命中「不喜欢」规则（歌名、歌手或「歌名+歌手」组合）。
/// [info] 可以是普通歌曲信息，也可以是下载列表条目（带 progress 字段，歌曲信息在 metadata.musicInfo 中）。
bool hasDislike(Map<String, dynamic> info) {
  if (info.containsKey('progress')) info = asMap(asMap(info['metadata'])['musicInfo']);
  final name = _fix(info['name']);
  final singer = _fix(info['singer']);
  return state.dislikeInfo.musicNames.contains(name) ||
      state.dislikeInfo.singerNames.contains(singer) ||
      state.dislikeInfo.names.contains('$name${SplitChar.dislikeName}$singer');
}

/// 替换全部「不喜欢」规则并广播 dislike_changed。
void setDislikeInfo(DislikeInfo dislikeInfo) {
  state.dislikeInfo.rules = dislikeInfo.rules;
  state.dislikeInfo.names = dislikeInfo.names;
  state.dislikeInfo.musicNames = dislikeInfo.musicNames;
  state.dislikeInfo.singerNames = dislikeInfo.singerNames;
  event.dislike_changed();
}
