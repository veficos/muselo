import 'package:flutter/widgets.dart';

import '../../event/state_event.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/frame.dart' show requestAnimationFrame;
import '../../store/setting/state.dart';

/// 对应 useTextShadow
final textShadowNotifier = ValueNotifier<bool>(legacyTruthy(settingState.setting['theme.fontShadow']));

void initTextShadowListener() {
  textShadowNotifier.value = legacyTruthy(settingState.setting['theme.fontShadow']);
  stateEvent.on('configUpdated', (List<String> keys, Map<String, dynamic> setting) {
    if (!keys.contains('theme.fontShadow')) return;
    requestAnimationFrame(() {
      textShadowNotifier.value = legacyTruthy(setting['theme.fontShadow']);
    });
  });
}
