import '../../../config/legacy_values.dart' show legacyTruthy;
import 'dart:async';

import '../../../config/global_data.dart';
import '../../../utils/legacy_undefined.dart';
import '../../../utils/legacy_string.dart';
import '../../../utils/legacy_array_property.dart';
import '../../../utils/data.dart' show getPlayInfo;
import '../../list.dart';
import '../../player/player.dart';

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
