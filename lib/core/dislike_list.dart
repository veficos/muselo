import '../event/dislike_event.dart';
import '../store/dislike_list/action.dart' as action;
import '../utils/dislike_manage.dart' show DislikeInfo;

export '../utils/dislike_manage.dart' show getDislikeInfo, DislikeInfo;

/// infos: [{name, singer}]
Future<void> addDislikeInfo(List<Map<String, dynamic>> infos) async {
  await dislikeEvent.dislike_music_add(infos);
}

Future<void> overwirteDislikeInfo(String rules) async {
  await dislikeEvent.dislike_data_overwrite(rules);
}

/// info: Muselo.Music.MusicInfo | Muselo.Download.ListItem | null
bool hasDislike(Map<String, dynamic>? info) {
  if (info == null) return false;
  return action.hasDislike(info);
}

void setDislikeInfo(DislikeInfo info) {
  action.setDislikeInfo(info);
}
