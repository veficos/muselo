import 'dart:async';

import '../config/global_data.dart';
import '../config/legacy_values.dart' show legacyPrimitiveEqual;
import '../event/state_event.dart';
import '../store/setting/state.dart';
import '../utils/frame.dart';
import '../utils/legacy_string.dart' show legacyString;
import '../utils/music_sdk/api_source.dart' show apiSourceInfo, supportQuality;
import 'common.dart';
import 'user_api.dart';

void setApiSource(dynamic apiId) {
  if (muselo.apiInitPromiseResolved) {
    final completer = Completer<dynamic>();
    muselo.apiInitPromise = completer.future;
    muselo.apiInitPromiseResolved = false;
    muselo.apiInitPromiseResolve = (dynamic result) {
      muselo.apiInitPromiseResolved = true;
      if (!completer.isCompleted) completer.complete(result);
    };
  }
  final apiKey = legacyString(apiId);
  if (RegExp(r'^user_api').hasMatch(apiKey)) {
    setUserApi(apiId).catchError((Object err) {
      if (!muselo.apiInitPromiseResolved) muselo.apiInitPromiseResolve(false);
      // ignore: avoid_print
      print(err);
      final api = apiSourceInfo
          .where((api) => api['disabled'] != true)
          .firstOrNull;
      if (api == null) return;
      if (!legacyPrimitiveEqual(
        api['id'],
        settingState.setting['common.apiSource'],
      ))
        setApiSource(api['id']);
    });
  } else {
    muselo.qualityList = supportQuality[apiKey] ?? {};
    destroyUserApi();
    if (!muselo.apiInitPromiseResolved) muselo.apiInitPromiseResolve(true);
  }

  if (!legacyPrimitiveEqual(apiId, settingState.setting['common.apiSource'])) {
    updateSetting({'common.apiSource': apiId});
    requestAnimationFrame(() {
      stateEvent.apiSourceUpdated(apiId);
    });
  }
}
