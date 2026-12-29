import '../event/dislike_event.dart';
import '../store/dislike_list/action.dart' as action;
import '../utils/dislike_manage.dart' show DislikeInfo;

export '../utils/dislike_manage.dart' show getDislikeInfo, DislikeInfo;

/// 添加不喜欢的歌曲规则；[infos] 每项含 `name` 与 `singer`。
Future<void> addDislikeInfo(List<Map<String, dynamic>> infos) async {
  await dislikeEvent.dislike_music_add(infos);
}

/// 用规则文本整体覆盖不喜欢列表。
Future<void> overwirteDislikeInfo(String rules) async {
  await dislikeEvent.dislike_data_overwrite(rules);
}

/// 歌曲是否命中不喜欢规则；[info] 为歌曲信息或下载列表项的 Map，null 时返回 false。
bool hasDislike(Map<String, dynamic>? info) {
  if (info == null) return false;
  return action.hasDislike(info);
}

void setDislikeInfo(DislikeInfo info) {
  action.setDislikeInfo(info);
}
