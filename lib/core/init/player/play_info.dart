import '../../../config/legacy_values.dart' show legacyTruthy;
import 'dart:async';

import '../../../config/global_data.dart';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/legacy_string.dart';
import '../../../utils/legacy_array_property.dart';
import '../../../utils/data.dart' show getPlayInfo;
import '../../list.dart';
import '../../player/player.dart';

/// 恢复上次的播放位置：列表与序号仍有效时载入那首歌（记录在 `muselo.restorePlayInfo` 供续播进度用），
/// 开启「启动后自动播放」时随即播放。
Future<void> init(Map<String, dynamic> setting) async {
  final info = await getPlayInfo();
  muselo.restorePlayInfo = null;
  if (!legacyTruthy(
        legacyNullish(info) ? legacyUndefined : legacyProperty(info, 'listId'),
      ) ||
      legacyJsonNumber(legacyProperty(info, 'index')) < 0) {
    return;
  }

  final list = await getListMusics(legacyProperty(info, 'listId'));
  if (!legacyTruthy(legacyArrayProperty(list, legacyProperty(info, 'index'))))
    return;
  muselo.restorePlayInfo = info;

  await playList(legacyProperty(info, 'listId'), legacyProperty(info, 'index'));

  if (legacyTruthy(setting['player.startupAutoPlay'])) Timer.run(play);
}
